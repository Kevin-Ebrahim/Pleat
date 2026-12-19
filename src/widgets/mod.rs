mod controls;
mod icons;
mod package;
use package::DefinitionFile;

use crate::{
    Files, Object, assets,
    config::{
        Configuration, Document, Field, Layout, Site, read,
        schema::{DEFINITION, settings},
    },
    section,
};
use anyhow::{Context, Result, ensure};
use controls::Source;
pub(crate) use controls::sources;
use serde::Serialize;
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    path::{Path, PathBuf},
};

#[derive(Serialize)]
pub struct Widget {
    pub id: String,
    source: Source,
    #[serde(flatten)]
    settings: Object,
}

impl Widget {
    fn require_popup(&self, site: &Site) -> Result<()> {
        ensure!(
            self.settings.contains_key("popup"),
            site.error(format!("{} has no popup", self.id))
        );
        Ok(())
    }
}

// Keep the referencing gesture's location until we have checked the target.
struct Resolved {
    path: PathBuf,
    widget: Widget,
    metadata: Option<Object>,
    definition_id: String,
    setting_definitions: Object,
    targets: BTreeMap<String, Site>,
}

fn popup_targets(settings: &Object, origin: &Field) -> BTreeMap<String, Site> {
    let mut targets = BTreeMap::new();
    if let Some(bindings) = settings.get("interactions").and_then(Value::as_object) {
        for (gesture, binding) in bindings {
            if let Some(id) = binding.as_str().and_then(|s| s.strip_prefix("popup:")) {
                targets
                    .entry(id.to_owned())
                    .or_insert_with(|| origin.child("interactions").child(gesture).site());
            }
        }
    }
    targets
}

#[derive(Serialize)]
pub struct Entry {
    pub id: String,
    pub placed: bool,
    pub activity: bool,
    #[serde(flatten)]
    pub definition: Definition,
}

#[derive(Serialize)]
#[serde(untagged)]
pub enum Definition {
    Resolved {
        path: PathBuf,
        definition_id: String,
        #[serde(skip_serializing_if = "Option::is_none")]
        metadata: Option<Object>,
        #[serde(skip_serializing_if = "Object::is_empty")]
        setting_definitions: Object,
        settings: Box<Widget>,
    },
    Invalid {
        error: String,
    },
}

pub fn entries(path: &Path, fallback: &Path, profile: Option<&str>) -> Result<Vec<Entry>> {
    Ok(Catalog::open(path, fallback, &mut Files::new(), profile)?.describe())
}

pub fn valid_widget_id(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .enumerate()
            .all(|(i, b)| b.is_ascii_lowercase() || b.is_ascii_digit() || i > 0 && b == b'-')
}

#[derive(Clone)]
pub enum WidgetChange {
    Install(PathBuf),
    Update(PathBuf),
    Remove,
}

// Resolve the proposed package at the point where normal lookup would find
// it. Nothing under the live widget ID changes during these checks.
pub fn validate_widget_change(
    layout: &Path,
    defaults: &Path,
    id: &str,
    proposal: WidgetChange,
) -> Result<()> {
    let has_layout = layout.try_exists()?;
    let library =
        || Library::directories(layout, defaults, Some((id.to_owned(), proposal.clone())));
    if let WidgetChange::Install(path) | WidgetChange::Update(path) = &proposal {
        let validate = || -> Result<()> {
            let mut files = Files::new();
            let mut preview = Catalog::standalone(path, "custom", &mut files)?;
            if has_layout {
                // Check defaults even if no instance is placed. The actual
                // layout resolves popup links, including named instances.
                preview.resolve(id, &mut files)?;
            } else {
                preview.library = library();
                preview.load(&mut files)?;
            }
            Ok(())
        };
        validate().with_context(|| format!("invalid package '{id}'"))?;
    }
    if !has_layout {
        return Ok(());
    }
    let document = read(layout)?;
    let profiles = section(document.value(), "profiles", "profiles")?;
    for profile in std::iter::once("base").chain(profiles.keys().map(String::as_str)) {
        // A shared layout can name a machine-specific file absent on this host.
        if profile != "base"
            && let Some(file) = profiles[profile].as_str()
            && !layout.with_file_name(file).try_exists()?
        {
            eprintln!("Skipped unavailable profile '{profile}'");
            continue;
        }
        let mut files = Files::new();
        let catalog = Catalog {
            library: library(),
            layout: Layout::read(layout, &mut files, Some(profile))?,
        };
        let validate = || -> Result<()> {
            let overrides = catalog.layout.overrides.value();
            if !matches!(proposal, WidgetChange::Remove) && !overrides.contains_key(id) {
                catalog.validate_unplaced(id, &mut files)?;
            }
            for (name, settings) in overrides {
                let alias = settings.get("use").and_then(Value::as_str);
                ensure!(
                    !matches!(proposal, WidgetChange::Install(_))
                        || name != id
                        || alias.is_none_or(|other| other == id),
                    "'{id}' is already a named instance. Choose another ID with --as"
                );
                if alias.unwrap_or(name) == id {
                    catalog.validate_unplaced(name, &mut files)?;
                }
            }
            catalog.load(&mut files)?;
            Ok(())
        };
        validate().with_context(|| format!("{} (profile {profile})", layout.display()))?;
    }
    Ok(())
}

pub(crate) struct Catalog {
    library: Library,
    layout: Layout,
}

enum Library {
    Directories {
        roots: [PathBuf; 2],
        change: Option<(String, WidgetChange)>,
    },
    Single(String, DefinitionFile, Document),
}

impl Library {
    fn directories(layout: &Path, defaults: &Path, change: Option<(String, WidgetChange)>) -> Self {
        Self::Directories {
            roots: [layout.with_file_name("widgets"), defaults.join("widgets")],
            change,
        }
    }

    fn load(&self, id: &str, files: &mut Files) -> Result<(DefinitionFile, Document)> {
        match self {
            Self::Single(only, file, definition) => {
                ensure!(
                    only == id,
                    "standalone widget '{only}' needs another widget '{id}'"
                );
                Ok((file.clone(), definition.clone()))
            }
            Self::Directories { roots, change } => {
                let file = match change.as_ref().filter(|(name, _)| name == id) {
                    Some((_, WidgetChange::Install(path) | WidgetChange::Update(path))) => {
                        DefinitionFile::standalone(path, files)?.1
                    }
                    Some((_, WidgetChange::Remove)) => {
                        anyhow::bail!("'{id}' is still in use. Remove its layout references first")
                    }
                    None => DefinitionFile::find(roots, id, files)?,
                };
                let definition = read(&file.path)?;
                Ok((file, definition))
            }
        }
    }
}

impl Catalog {
    pub fn standalone(path: &Path, theme_source: &str, files: &mut Files) -> Result<Self> {
        let (id, file) = DefinitionFile::standalone(path, files)?;
        let definition = read(&file.path)?;
        Ok(Self {
            layout: Layout::preview(&file.path, &id, &definition, theme_source, files)?,
            library: Library::Single(id, file, definition),
        })
    }

    pub fn open(
        path: &Path,
        defaults: &Path,
        files: &mut Files,
        profile: Option<&str>,
    ) -> Result<Self> {
        Ok(Self {
            library: Library::directories(path, defaults, None),
            layout: Layout::read(path, files, profile)?,
        })
    }

    fn resolve(&self, name: &str, files: &mut Files) -> Result<Resolved> {
        ensure!(valid_widget_id(name), "invalid widget ID '{name}'");
        let mut overrides = self.layout.overrides.section(name)?;
        let reference = overrides.take("use");
        let id = reference
            .as_ref()
            .and_then(|node| node.value().as_str())
            .unwrap_or(name);
        let (file, mut definition) = self.library.load(id, files).map_err(|error| {
            if let Some(node) = &reference {
                error.context(
                    node.root()
                        .at(format!("widgets.{name}.use"))
                        .error(format!("cannot load '{id}'")),
                )
            } else {
                error
            }
        })?;
        DEFINITION.check(&definition, id)?;
        let metadata = definition
            .take("metadata")
            .map(|node| node.into_mapping().map(|doc| doc.into_value()))
            .transpose()?;
        let (setting_definitions, values) =
            settings::resolve(name, id, &mut definition, &mut overrides)?;
        let mut appearance = self.layout.styles.widget(name, &definition, &overrides)?;
        let choices = icons::resolve(name, [&overrides, &definition], files)?;

        let mut effective = definition;
        effective.apply_overrides(overrides);
        // A shared popup style must never create a popup on its own.
        let implicit_style = if effective.value().contains_key("popup") {
            None
        } else {
            appearance.take("popup")
        };
        effective.overlay(appearance);
        let origin = effective.root().at(name).widget(&file.path);
        let mut settings = effective.value().clone();
        file.resolve_commands(&mut settings, &origin, &values, files)?;
        let values = values.into_value();
        if !values.is_empty() {
            settings.insert("settings".into(), Value::Object(values));
        }
        let source = controls::resolve(&origin, &mut settings)?;
        if let Some(Value::Object(panel)) = settings.get_mut("popup")
            && let Some(style) = implicit_style
        {
            panel.extend(style.into_mapping()?.into_value());
        }
        let mut widget = Widget {
            id: name.into(),
            source,
            settings,
        };
        if !choices.is_empty() {
            widget.settings.insert("icons".into(), choices.into());
        }
        for key in ["popup", "activity"] {
            let Some(section) = widget.settings.get_mut(key) else {
                continue;
            };
            let Some(qml) = section["qml"].as_str() else {
                continue;
            };
            let field = origin.child(key).child("qml");
            let component = field
                .location
                .file
                .with_file_name(qml)
                .components()
                .collect::<PathBuf>();
            section["qml"] = assets::versioned_url(&component, files)
                .with_context(|| format!("{field}: missing {key} {}", component.display()))?
                .into();
        }
        let targets = popup_targets(&widget.settings, &origin);
        Ok(Resolved {
            path: file.path,
            definition_id: id.to_owned(),
            setting_definitions,
            metadata,
            widget,
            targets,
        })
    }

    fn describe(mut self) -> Vec<Entry> {
        let mut names = BTreeSet::new();
        if let Library::Directories { roots, .. } = &self.library {
            DefinitionFile::discover(roots, &mut names);
        }
        let mut shadowed = Vec::new();
        for (id, settings) in self.layout.overrides.value() {
            if let Some(target) = settings.get("use").and_then(Value::as_str) {
                if target != id && names.contains(id) {
                    shadowed.push(id.clone());
                }
                names.insert(id.clone());
            }
        }
        names.extend(self.layout.activities.keys().cloned());
        let placed = &self.layout.names;
        for id in placed {
            names.remove(id);
        }
        let mut entries: Vec<_> = placed
            .iter()
            .chain(&names)
            .enumerate()
            .map(|(index, id)| {
                let definition = match self.resolve(id, &mut Files::new()) {
                    Ok(found) => Definition::Resolved {
                        path: found.path,
                        definition_id: found.definition_id,
                        setting_definitions: found.setting_definitions,
                        metadata: found.metadata,
                        settings: Box::new(found.widget),
                    },
                    Err(e) => Definition::Invalid {
                        error: format!("{e:#}"),
                    },
                };
                Entry {
                    id: id.clone(),
                    placed: index < placed.len(),
                    activity: self.layout.activities.contains_key(id),
                    definition,
                }
            })
            .collect();

        // Keep the instance's resolved settings and report any errors in
        // the unrelated definition that shares its name.
        for id in shadowed {
            self.layout.overrides.take(&id);
            if let Err(e) = self.resolve(&id, &mut Files::new()) {
                entries.push(Entry {
                    id,
                    placed: false,
                    activity: false,
                    definition: Definition::Invalid {
                        error: format!("{e:#}"),
                    },
                });
            }
        }
        entries
    }

    fn validate_unplaced(&self, name: &str, files: &mut Files) -> Result<()> {
        // Placed buttons get these checks during load. Check the others
        // without adding their popup providers to the running layout.
        if self.layout.names.iter().any(|id| id == name) {
            return Ok(());
        }
        for (id, site) in self.resolve(name, files)?.targets {
            if let Some(target) = self
                .resolve_layout(&id, files)
                .with_context(|| site.error(format!("popup target '{id}'")))?
            {
                target.widget.require_popup(&site)?;
            }
        }
        Ok(())
    }

    fn resolve_layout(&self, id: &str, files: &mut Files) -> Result<Option<Resolved>> {
        // A copied layout can refer to several packages that have yet to be
        // installed. Only a new install may skip those absent definitions.
        let installing = matches!(
            self.library,
            Library::Directories {
                change: Some((_, WidgetChange::Install(_))),
                ..
            }
        );
        match self.resolve(id, files) {
            Err(error) if installing && error.is::<package::MissingDefinition>() => {
                eprintln!("Still missing a widget: {error:#}");
                Ok(None)
            }
            result => result.map(Some),
        }
    }

    pub(crate) fn load(mut self, files: &mut Files) -> Result<Configuration> {
        let mut targets = BTreeMap::new();
        let mut widgets = Vec::new();
        for id in &self.layout.names {
            let Some(found) = self.resolve_layout(id, files)? else {
                self.layout.feedback.remove(id);
                continue;
            };
            targets.extend(found.targets);
            widgets.push(found.widget);
        }
        let mut auxiliary = vec![];
        let mut settings = section(&self.layout.styles.bar, "clock", "bar.clock")?.clone();
        let visible = settings.get("visible") != Some(&Value::Bool(false));
        settings.retain(|key, _| {
            !matches!(
                key.as_str(),
                "background" | "border_color" | "border_width" | "radius" | "visible"
            )
        });
        settings.insert("source".into(), "clock".into());
        let clock = self.layout.clock.root().at("bar.clock");
        let source = controls::resolve(&clock, &mut settings)?;
        if visible {
            // Only replace a clock that the layout added implicitly.
            if !self.layout.clock_placed && widgets.iter().any(|w| w.source == Source::Clock) {
                self.layout
                    .islands
                    .retain(|island| island["id"] != "bar.clock");
            } else {
                targets.extend(popup_targets(&settings, &clock));
                auxiliary.push(Widget {
                    id: "bar.clock".into(),
                    source,
                    settings,
                });
            }
        }

        // A bar button, a popup shortcut and an activity share one provider by ID.
        for id in targets
            .keys()
            .chain(self.layout.activities.keys())
            .collect::<BTreeSet<_>>()
        {
            if !widgets.iter().chain(&auxiliary).any(|w| w.id == *id) {
                let found = self.resolve_layout(id, files).map_err(|error| {
                    match self.layout.activities.get(id) {
                        Some(site) => error.context(site.error(format!("activity '{id}'"))),
                        None => error.context(targets[id].error(format!("popup target '{id}'"))),
                    }
                })?;
                if let Some(found) = found {
                    auxiliary.push(found.widget);
                }
            }
        }
        for widget in widgets.iter().chain(&auxiliary) {
            let id = &widget.id;
            if let Some(site) = self.layout.activities.get(id) {
                ensure!(
                    matches!(
                        widget.source,
                        Source::Media | Source::Timer | Source::Stopwatch
                    ) || widget.settings.contains_key("activity"),
                    site.error(format!("dynamic activity '{id}' needs media, timer, stopwatch or a custom activity definition"))
                );
            }
            if let Some(site) = targets.get(id) {
                widget.require_popup(site)?;
            }
        }
        ensure!(
            widgets
                .iter()
                .chain(&auxiliary)
                .filter(|w| w.source == Source::Audio)
                .count()
                <= 1,
            "only one audio control is supported"
        );
        let layout = self.layout;
        for (id, site) in &layout.feedback {
            ensure!(
                widgets.iter().any(|w| w.id == *id
                    && matches!(w.source, Source::Audio | Source::Brightness | Source::NightLight)),
                site.error(format!("dynamic feedback {id} must reference a placed audio, brightness or night-light widget"))
            );
        }
        Ok(Configuration {
            profile: layout.profile,
            theme: layout.styles.theme,
            bar: layout.styles.bar,
            islands: layout.islands,
            auxiliary,
            widgets,
            trackpad_speed: layout.trackpad_speed,
            reduced: layout.reduced,
        })
    }
}

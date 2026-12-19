mod controls;
mod icons;
mod inspect;
pub use inspect::*;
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
}

fn popup_targets(settings: &Object, origin: &Field) -> Vec<(String, Site)> {
    let mut targets = vec![];
    if let Some(bindings) = settings.get("interactions").and_then(Value::as_object) {
        for (gesture, binding) in bindings {
            if let Some(id) = binding.as_str().and_then(|s| s.strip_prefix("popup:")) {
                targets.push((
                    id.to_owned(),
                    origin.child("interactions").child(gesture).site(),
                ));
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
    Ok(catalogue(path, fallback, profile)?.0)
}

pub fn catalogue(
    path: &Path,
    fallback: &Path,
    profile: Option<&str>,
) -> Result<(Vec<Entry>, Inspection)> {
    Catalog::open(path, fallback, &mut Files::new(), profile)?.describe()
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

#[derive(Default)]
pub struct Usage {
    pub checked: Vec<String>,
    pub skipped: Vec<String>,
    pub references: Vec<(String, Reference)>,
    pub missing: BTreeSet<String>,
}

pub fn usage(layout: &Path, defaults: &Path) -> Result<Usage> {
    profiles(layout, defaults, None)
}

pub fn validate_widget_change(
    layout: &Path,
    defaults: &Path,
    id: &str,
    proposal: WidgetChange,
) -> Result<Usage> {
    profiles(layout, defaults, Some((id, proposal)))
}

// Resolve the staged copy in place of the installed ID, without publishing it.
// Retain all references before checking a removal, even across profiles.
fn profiles(layout: &Path, defaults: &Path, change: Option<(&str, WidgetChange)>) -> Result<Usage> {
    let mut report = Usage::default();
    let library = || {
        Library::directories(
            layout,
            defaults,
            change.as_ref().map(|(id, op)| (id.to_string(), op.clone())),
        )
    };
    let mut files = Files::new();
    let empty = Catalog {
        library: library(),
        layout: Layout::empty(layout, &mut files)?,
    };
    let mut unplaced = empty.definition_names();
    if let Some((id, proposal)) = &change {
        if matches!(proposal, WidgetChange::Remove) {
            unplaced.remove(*id);
        } else {
            unplaced.insert(id.to_string());
            empty
                .resolve(id, &mut files)
                .with_context(|| format!("invalid package '{id}'"))?;
        }
    }
    let mut catalogs = Vec::new();
    if layout.try_exists()? {
        let document = read(layout)?;
        let profiles = section(document.value(), "profiles", "profiles")?;
        for name in std::iter::once("base").chain(profiles.keys().map(String::as_str)) {
            if name != "base"
                && let Some(file) = profiles[name].as_str()
                && !layout.with_file_name(file).try_exists()?
            {
                report.skipped.push(name.to_owned());
                continue;
            }
            let catalog = Catalog {
                library: library(),
                layout: Layout::read(layout, &mut files, Some(name))?,
            };
            for instance in catalog
                .layout
                .names
                .iter()
                .chain(catalog.layout.overrides.value().keys())
                .chain(catalog.layout.activities.keys())
            {
                unplaced.remove(catalog.definition_id(instance));
            }
            catalogs.push((name.to_owned(), catalog));
        }
    } else {
        catalogs.push(("base".into(), empty));
    }
    let mut validation = Ok(());
    for (profile, catalog) in &catalogs {
        let mut inspection = Inspection::default();
        let result = catalog.dependencies(&unplaced, &mut files, &mut inspection);
        // Removals report all incoming references across profiles first.
        if let Some((id, proposal)) = &change
            && validation.is_ok()
        {
            let checked = match proposal {
                WidgetChange::Remove => result,
                _ => catalog
                    .validate_shortcuts(id, proposal, &mut inspection, &mut files)
                    .and(result),
            };
            validation =
                checked.with_context(|| format!("{} (profile {profile})", layout.display()));
        }
        report.checked.push(profile.clone());
        report.references.extend(
            inspection
                .references
                .into_iter()
                .map(|r| (profile.clone(), r)),
        );
        report.missing.extend(inspection.missing);
    }
    if let Some((id, proposal)) = change {
        if matches!(proposal, WidgetChange::Remove) {
            let mut issues = Vec::new();
            for (name, r) in &report.references {
                if r.definition == id {
                    issues.push(format!(
                        "  profile {name}  {}:{}  {}  {}",
                        r.site.file.display(),
                        r.site.line,
                        r.instance,
                        r.placement
                    ));
                }
            }
            ensure!(
                issues.is_empty(),
                "Cannot remove {id}. It is still in use.\n{}\nRemove these references and try again. {id} is still installed.",
                issues.join("\n")
            );
        }
        validation?;
    }
    Ok(report)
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
    pub fn standalone(
        path: &Path,
        theme_source: &str,
        files: &mut Files,
        overrides: &[String],
    ) -> Result<Self> {
        let (id, file) = DefinitionFile::standalone(path, files)?;
        let definition = read(&file.path)?;
        Ok(Self {
            layout: Layout::preview(&file.path, &id, &definition, theme_source, files, overrides)?,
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
        self.resolve_recording(name, files, None)
    }

    fn resolve_recording(
        &self,
        name: &str,
        files: &mut Files,
        report: Option<&mut Inspection>,
    ) -> Result<Resolved> {
        ensure!(valid_widget_id(name), "invalid widget ID '{name}'");
        let mut overrides = self.layout.overrides.section(name)?;
        let reference = overrides.take("use");
        let id = self.definition_id(name);
        let (file, mut definition) = self.library.load(id, files).map_err(|error| {
            let error = if error.is::<package::MissingDefinition>() {
                let names = self.definition_names();
                let hint = crate::config::suggestion(id, names.iter().map(String::as_str));
                error.context(format!(
                    "Unknown definition '{id}'.{hint} See `pleat widgets`"
                ))
            } else {
                error
            };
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
        // Missing helpers or QML do not erase a declared shortcut.
        if let Some(report) = report {
            self.shortcuts(report, name, &popup_targets(&settings, &origin));
        }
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
        Ok(Resolved {
            path: file.path,
            definition_id: id.to_owned(),
            setting_definitions,
            metadata,
            widget,
        })
    }

    fn definition_names(&self) -> BTreeSet<String> {
        let mut names = BTreeSet::new();
        if let Library::Directories { roots, .. } = &self.library {
            DefinitionFile::discover(roots, &mut names);
        }
        names
    }

    fn describe(mut self) -> Result<(Vec<Entry>, Inspection)> {
        let mut report = self.placements();
        let mut has_clock = false;
        let mut names = self.definition_names();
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
                let links = (index < placed.len()).then_some(&mut report);
                let definition = match self.resolve_recording(id, &mut Files::new(), links) {
                    Ok(found) => {
                        if index < placed.len() {
                            has_clock |= found.widget.source == Source::Clock;
                        }
                        Definition::Resolved {
                            path: found.path,
                            definition_id: found.definition_id,
                            setting_definitions: found.setting_definitions,
                            metadata: found.metadata,
                            settings: Box::new(found.widget),
                        }
                    }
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
        self.clock(has_clock, &mut report)?;
        Ok((entries, report))
    }

    fn definition_id<'a>(&'a self, name: &'a str) -> &'a str {
        self.layout
            .overrides
            .value()
            .get(name)
            .and_then(|settings| settings["use"].as_str())
            .unwrap_or(name)
    }

    fn validate_shortcuts(
        &self,
        id: &str,
        proposal: &WidgetChange,
        inspection: &mut Inspection,
        files: &mut Files,
    ) -> Result<()> {
        ensure!(
            !matches!(proposal, WidgetChange::Install(_)) || self.definition_id(id) == id,
            "'{id}' is already a named instance. Choose another ID with --as"
        );
        for reference in &inspection.references {
            let Some(from) = &reference.popup_from else {
                continue;
            };
            if reference.definition != id && self.definition_id(from) != id {
                continue;
            }
            let target = &reference.instance;
            match self.resolve(target, files) {
                Ok(found) => found.widget.require_popup(&reference.site)?,
                Err(e)
                    if matches!(proposal, WidgetChange::Install(_))
                        && e.is::<package::MissingDefinition>() =>
                {
                    inspection.missing.insert(reference.definition.clone());
                }
                Err(e) => {
                    return Err(e.context(reference.site.error(format!("popup target '{target}'"))));
                }
            }
        }
        Ok(())
    }

    fn clock(&self, has_clock: bool, report: &mut Inspection) -> Result<Option<Widget>> {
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
        report.replaced_clock = visible && !self.layout.clock_placed && has_clock;
        if !visible || report.replaced_clock {
            return Ok(None);
        }
        let shortcuts = popup_targets(&settings, &clock);
        self.shortcuts(report, "bar.clock", &shortcuts);
        Ok(Some(Widget {
            id: "bar.clock".into(),
            source,
            settings,
        }))
    }

    // Resolve the providers the bar actually loads. Record every incoming
    // gesture, but only follow shortcuts from buttons and the visible clock.
    fn active(
        &self,
        files: &mut Files,
        report: &mut Inspection,
    ) -> Result<(Vec<Widget>, Vec<Widget>)> {
        *report = self.placements();
        let mut widgets = Vec::new();
        let mut first_error = None;
        let mut resolve = |id: &str, report: &mut Inspection, site: Option<&Site>| match self
            .resolve_recording(id, files, Some(report))
        {
            Ok(found) => {
                report.instances.insert(id.into(), self.instance(&found));
                Some(found)
            }
            Err(mut error) => {
                if error.is::<package::MissingDefinition>() {
                    report.missing.insert(self.definition_id(id).to_owned());
                    if matches!(
                        self.library,
                        Library::Directories {
                            change: Some((_, WidgetChange::Install(_))),
                            ..
                        }
                    ) {
                        return None;
                    }
                }
                if let Some(site) = site {
                    let kind = if self.layout.activities.contains_key(id) {
                        "activity"
                    } else {
                        "popup target"
                    };
                    error = error.context(site.error(format!("{kind} '{id}'")));
                }
                report.errors.insert(id.into(), format!("{error:#}"));
                first_error.get_or_insert(error);
                None
            }
        };
        for id in &self.layout.names {
            if let Some(found) = resolve(id, report, None) {
                widgets.push(found.widget);
            }
        }
        let mut auxiliary = Vec::new();
        if let Some(clock) =
            self.clock(widgets.iter().any(|w| w.source == Source::Clock), report)?
        {
            auxiliary.push(clock);
        }
        let targets: BTreeMap<_, _> = report
            .references
            .iter()
            .filter(|r| r.active && r.popup_from.is_some())
            .map(|r| (r.instance.clone(), r.site.clone()))
            .collect();
        for id in targets
            .keys()
            .chain(self.layout.activities.keys())
            .collect::<BTreeSet<_>>()
        {
            if !self.layout.placements.contains_key(id) {
                let site = self.layout.activities.get(id).or_else(|| targets.get(id));
                if let Some(found) = resolve(id, report, site) {
                    auxiliary.push(found.widget);
                }
            }
        }
        if let Some(error) = first_error {
            return Err(error);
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
        for (id, site) in &self.layout.feedback {
            // Only restoration can leave a placed definition unresolved here.
            if self.layout.names.contains(id) && !report.instances.contains_key(id) {
                continue;
            }
            ensure!(
                widgets.iter().any(|w| w.id == *id
                    && matches!(w.source, Source::Audio | Source::Brightness | Source::NightLight)),
                site.error(format!("dynamic feedback {id} must reference a placed audio, brightness or night-light widget"))
            );
        }
        Ok((widgets, auxiliary))
    }

    pub(crate) fn load(self, files: &mut Files) -> Result<Configuration> {
        self.load_with_report(files, &mut Inspection::default())
    }

    pub(crate) fn load_with_report(
        self,
        files: &mut Files,
        report: &mut Inspection,
    ) -> Result<Configuration> {
        let (widgets, auxiliary) = self.active(files, report)?;
        let mut layout = self.layout;
        if report.replaced_clock {
            layout.islands.retain(|island| island["id"] != "bar.clock");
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

mod controls;
mod icons;
mod inspect;
pub use inspect::*;
mod package;
use package::DefinitionFile;

use crate::{
    Files, Object, assets,
    config::{
        Configuration, Document, Field, Layout, Outcome, Site, read,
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
    cell::OnceCell,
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
    pub fn kind(&self) -> &'static str {
        let activity = self.settings.get("activity");
        let popup = self
            .settings
            .get("popup")
            .is_some_and(|p| p.get("qml").is_some());
        match (activity, popup) {
            (Some(a), true) if a.get("qml").is_some() => "QML activity and popup",
            (Some(a), false) if a.get("qml").is_some() => "QML activity",
            (Some(_), true) => "Command activity and QML popup",
            (Some(_), false) => "Command activity",
            (None, true) => "QML popup",
            (None, false) if self.source == Source::Command => "Command",
            _ => self.source.name(),
        }
    }

    fn require_popup(&self, sites: &[Site]) -> Result<()> {
        if let Some((first, rest)) = sites.split_first() {
            ensure!(
                self.settings.contains_key("popup"),
                first
                    .error(format!("{} has no popup", self.id))
                    .with_related(rest)
            );
        }
        Ok(())
    }
}

// The definition and its effective bindings can survive a failed instance.
struct Resolution {
    source: Option<Source>,
    targets: Vec<Reference>,
    provider: Result<Resolved>,
    definition_error: Option<anyhow::Error>,
}

struct Resolved {
    path: PathBuf,
    widget: Widget,
    metadata: Option<Object>,
    definition_id: String,
    setting_definitions: Object,
    origins: BTreeMap<String, Origin>,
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
        error: LayoutError,
    },
}

impl Definition {
    fn resolved(found: Resolved) -> Self {
        Self::Resolved {
            path: found.path,
            definition_id: found.definition_id,
            setting_definitions: found.setting_definitions,
            metadata: found.metadata,
            settings: Box::new(found.widget),
        }
    }

    fn invalid(id: &str, cause: anyhow::Error) -> Self {
        Self::Invalid {
            error: LayoutError {
                failure: Failure::Provider(id.into()),
                cause,
            },
        }
    }
}

pub fn entries(path: &Path, fallback: &Path, profile: Option<&str>) -> Result<Vec<Entry>> {
    Ok(Catalog::open(path, fallback, &mut Files::new(), profile, &mut None)?.describe())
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
    let library =
        || Library::directories(layout, defaults, Some((id.to_owned(), proposal.clone())));
    // Check package defaults independently of any layout overrides.
    let mut files = Files::new();
    let catalog = Catalog::new(library(), Layout::empty(layout, &mut files)?);
    let mut unplaced = catalog.definition_names();
    if matches!(proposal, WidgetChange::Remove) {
        unplaced.remove(id);
    } else {
        unplaced.insert(id.to_owned());
        catalog
            .resolve(id, &mut files)
            .provider
            .with_context(|| format!("invalid package '{id}'"))?;
    }
    if !layout.try_exists()? {
        return catalog.validate_unplaced(id, &proposal, &unplaced, &mut files);
    }
    let document = read(layout)?;
    let profiles = section(document.value(), "profiles", "profiles")?;
    let mut catalogs = Vec::new();
    for profile in std::iter::once("base").chain(profiles.keys().map(String::as_str)) {
        // A shared layout can name a machine-specific file absent on this host.
        if profile != "base"
            && let Some(file) = profiles[profile].as_str()
            && !layout.with_file_name(file).try_exists()?
        {
            eprintln!("Skipped unavailable profile '{profile}'");
            continue;
        }
        let catalog = Catalog::new(
            library(),
            Layout::read(layout, &mut files, Some(profile), &mut None)?,
        );
        // Only check a definition as a standalone shortcut when no profile
        // uses it. Each placement or explicit instance has its own bindings.
        for name in catalog
            .layout
            .buttons()
            .chain(catalog.layout.overrides.value().keys())
        {
            unplaced.remove(catalog.layout.definition_id(name));
        }
        catalogs.push((profile, catalog));
    }
    for (profile, catalog) in catalogs {
        catalog
            .validate_unplaced(id, &proposal, &unplaced, &mut files)
            .and_then(|()| catalog.analyze(&mut files).inspection.validate())
            .with_context(|| format!("{} (profile {profile})", layout.display()))?;
    }
    Ok(())
}

pub(crate) struct Analysis {
    pub inspection: Inspection,
    pub outcome: Outcome,
}

pub(crate) struct Catalog {
    library: Library,
    layout: Layout,
    candidates: OnceCell<Candidates>,
}

struct Candidates {
    definitions: BTreeSet<String>,
    instances: BTreeSet<String>,
}

impl Candidates {
    fn new(roots: &[PathBuf], layout: &Layout) -> Self {
        let definitions = DefinitionFile::candidates(roots);
        // A placement or shortcut selects an instance in this profile.
        // An explicit use always selects a definition directly.
        let instances = definitions
            .iter()
            .chain(layout.overrides.value().keys())
            .filter(|name| {
                valid_widget_id(name) && definitions.contains(layout.definition_id(name))
            })
            .cloned()
            .collect();
        Self {
            definitions,
            instances,
        }
    }
}

enum Library {
    Directories {
        roots: [PathBuf; 2],
        change: Option<(String, WidgetChange)>,
    },
    Single(String, DefinitionFile, Document),
}

fn still_in_use(id: &str) -> String {
    format!("'{id}' is still in use. Remove its layout references first")
}

impl Library {
    fn roots(layout: &Path, defaults: &Path) -> [PathBuf; 2] {
        [layout.with_file_name("widgets"), defaults.join("widgets")]
    }

    fn directories(layout: &Path, defaults: &Path, change: Option<(String, WidgetChange)>) -> Self {
        Self::Directories {
            roots: Self::roots(layout, defaults),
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
                        anyhow::bail!(still_in_use(id))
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
    fn new(library: Library, layout: Layout) -> Self {
        Self {
            library,
            layout,
            candidates: OnceCell::new(),
        }
    }

    pub fn standalone(path: &Path, theme_source: &str, files: &mut Files) -> Result<Self> {
        let (id, file) = DefinitionFile::standalone(path, files)?;
        let definition = read(&file.path)?;
        let layout = Layout::preview(&file.path, &id, &definition, theme_source, files)?;
        Ok(Self::new(Library::Single(id, file, definition), layout))
    }

    pub fn open(
        path: &Path,
        defaults: &Path,
        files: &mut Files,
        profile: Option<&str>,
        selected: &mut Option<String>,
    ) -> Result<Self> {
        Ok(Self::new(
            Library::directories(path, defaults, None),
            Layout::read(path, files, profile, selected)?,
        ))
    }

    fn resolve(&self, name: &str, files: &mut Files) -> Resolution {
        let mut overrides = match self.layout.overrides.section(name) {
            Ok(overrides) => overrides,
            Err(error) => {
                return Resolution {
                    source: None,
                    targets: Vec::new(),
                    provider: Err(error),
                    definition_error: None,
                };
            }
        };
        let reference = overrides
            .take("use")
            .filter(|_| !Layout::is_bar_element(name));
        let id = self.layout.definition_id(name);
        // Lookup validates the definition ID before constructing paths.
        // An explicit use can be valid even if the instance ID isn't.
        let loaded = self.library.load(id, files).map_err(|mut error| {
            if let Some(missing) = error.downcast_mut::<package::MissingDefinition>()
                && let Library::Directories { roots, .. } = &self.library
            {
                let candidates = self
                    .candidates
                    .get_or_init(|| Candidates::new(roots, &self.layout));
                let closest = |names: &BTreeSet<String>| {
                    crate::config::closest(id, names.iter().map(String::as_str)).map(str::to_owned)
                };
                missing.suggestion = if reference.is_some() {
                    closest(&candidates.definitions).map(WidgetSuggestion::Definition)
                } else {
                    closest(&candidates.instances).map(WidgetSuggestion::Instance)
                };
            }
            if let Some(node) = &reference {
                error.context(
                    node.root()
                        .at(format!("widgets.{name}.use"))
                        .error(format!("cannot load '{id}'")),
                )
            } else {
                error
            }
        });
        let definition = loaded.as_ref().ok();
        let source = definition.and_then(|(_, doc)| Source::from_definition(doc.value()));
        let targets = self.shortcuts(name, definition, &overrides);
        if reference.is_some() && !valid_widget_id(name) {
            return Resolution {
                source,
                targets,
                provider: Err(anyhow::anyhow!("invalid widget ID '{name}'")),
                definition_error: loaded.err(),
            };
        }
        let provider = loaded.and_then(|loaded| self.build(name, id, loaded, overrides, files));
        Resolution {
            source,
            targets,
            provider,
            definition_error: None,
        }
    }

    fn definition(&self, id: &str) -> Result<Resolved> {
        let mut files = Files::new();
        let loaded = self.library.load(id, &mut files)?;
        self.build(id, id, loaded, self.layout.overrides.empty(), &mut files)
    }

    fn build(
        &self,
        name: &str,
        id: &str,
        (file, mut definition): (DefinitionFile, Document),
        mut overrides: Document,
        files: &mut Files,
    ) -> Result<Resolved> {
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
        let (values, origins) = values.into_parts(name, &self.layout.resets);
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
            origins,
        })
    }

    fn definition_names(&self) -> BTreeSet<String> {
        match &self.library {
            Library::Directories { roots, .. } => DefinitionFile::discover(roots),
            Library::Single(..) => BTreeSet::new(),
        }
    }

    fn describe(&self) -> Vec<Entry> {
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
        let activities: BTreeSet<_> = self.layout.activities().map(|r| &r.instance).collect();
        names.extend(activities.iter().copied().cloned());
        for id in self.layout.buttons() {
            names.remove(id);
        }
        let mut entries: Vec<_> = self
            .layout
            .buttons()
            .map(|id| (id, true))
            .chain(names.iter().map(|id| (id, false)))
            .map(|(id, placed)| {
                let definition = match self.resolve(id, &mut Files::new()).provider {
                    Ok(found) => Definition::resolved(found),
                    Err(e) => Definition::invalid(id, e),
                };
                Entry {
                    id: id.clone(),
                    placed,
                    activity: activities.contains(id),
                    definition,
                }
            })
            .collect();

        // Keep the instance's resolved settings and report any errors in
        // the unrelated definition that shares its name.
        for id in shadowed {
            if let Err(e) = self.definition(&id) {
                entries.push(Entry {
                    definition: Definition::invalid(&id, e),
                    id,
                    placed: false,
                    activity: false,
                });
            }
        }
        entries
    }

    fn validate_unplaced(
        &self,
        id: &str,
        proposal: &WidgetChange,
        unplaced: &BTreeSet<String>,
        files: &mut Files,
    ) -> Result<()> {
        let overrides = self.layout.overrides.value();
        ensure!(
            !matches!(proposal, WidgetChange::Install(_)) || self.layout.definition_id(id) == id,
            "'{id}' is already a named instance. Choose another ID with --as"
        );

        if matches!(proposal, WidgetChange::Remove)
            && let Some(alias) = self
                .layout
                .references
                .iter()
                .find(|r| matches!(r.kind, ReferenceKind::DefinitionUse) && r.definition == id)
        {
            return Err(alias.site.error(still_in_use(id)).into());
        }

        // Reserved elements read their bindings from bar, never widgets.
        let mut names = unplaced.clone();
        names.extend(
            overrides
                .keys()
                .filter(|name| !Layout::is_bar_element(name))
                .cloned(),
        );
        for placed in self.layout.buttons() {
            names.remove(placed);
        }

        // Check both ends of each affected shortcut without making an
        // unrelated broken definition a prerequisite for package changes.
        for name in names {
            let changed = self.layout.definition_id(&name) == id;
            let resolution = self.resolve(&name, files);
            if changed {
                resolution.provider?;
            }
            for reference in resolution.targets {
                let target = reference.instance;
                let site = reference.site;
                if !changed && reference.definition != id {
                    continue;
                }
                if let Some(found) = self
                    .allow_missing(self.resolve(&target, files).provider)
                    .with_context(|| site.error(format!("popup target '{target}'")))?
                {
                    found.widget.require_popup(&[site])?;
                }
            }
        }
        Ok(())
    }

    fn allow_missing(&self, provider: Result<Resolved>) -> Result<Option<Resolved>> {
        // A copied layout can refer to several packages that have yet to be
        // installed. Only a new install may skip those absent definitions.
        let installing = matches!(
            self.library,
            Library::Directories {
                change: Some((_, WidgetChange::Install(_))),
                ..
            }
        );
        match provider {
            Err(error) if installing && error.is::<package::MissingDefinition>() => {
                eprintln!("Still missing a widget: {error:#}");
                Ok(None)
            }
            result => result.map(Some),
        }
    }

    fn provider(
        &self,
        id: &str,
        resolution: Resolution,
        report: &mut Inspection,
        context: Option<(&str, &Site)>,
    ) -> Option<Widget> {
        match self.allow_missing(resolution.provider) {
            Ok(Some(found)) => {
                if !found.setting_definitions.is_empty() {
                    report
                        .declarations
                        .entry(found.definition_id.clone())
                        .or_insert(found.setting_definitions);
                }
                let instance = self.instance(&found.widget, found.definition_id, found.origins);
                report.instances.insert(id.into(), instance);
                Some(found.widget)
            }
            Ok(None) => None,
            Err(mut error) => {
                if let Some((kind, site)) = context {
                    error = error.context(site.error(format!("{kind} '{id}'")));
                }
                report.record(Failure::Provider(id.into()), error);
                if let Some(error) = resolution.definition_error {
                    report.record(Failure::Provider(id.into()), error);
                }
                None
            }
        }
    }

    // A snapshot exposes one primary error. Inspection retains every
    // independently established failure, including those across providers.
    pub(crate) fn analyze(self, files: &mut Files) -> Analysis {
        let mut inspection = self.layout_references();
        let config = self.configuration(files, &mut inspection);
        let outcome = match inspection.errors.first() {
            Some(error) => Outcome::Error(error.to_string()),
            None => Outcome::Config(Box::new(config)),
        };
        Analysis {
            inspection,
            outcome,
        }
    }

    fn clock(&self) -> Result<Widget> {
        let mut settings = section(&self.layout.styles.bar, "clock", "bar.clock")?.clone();
        settings.retain(|key, _| {
            !matches!(
                key.as_str(),
                "background" | "border_color" | "border_width" | "radius" | "visible"
            )
        });
        settings.insert("source".into(), "clock".into());
        let source = controls::resolve(&self.layout.clock.root().at("bar.clock"), &mut settings)?;
        Ok(Widget {
            id: "bar.clock".into(),
            source,
            settings,
        })
    }

    fn configuration(self, files: &mut Files, report: &mut Inspection) -> Configuration {
        // Keep clock errors first for snapshot consumers. Its shortcuts
        // only become active once we know the clock hasn't been replaced.
        let clock = match self.clock() {
            Ok(widget) => Some(widget),
            Err(error) => {
                report.record(Failure::Provider("bar.clock".into()), error);
                None
            }
        };
        let mut attempted = BTreeSet::new();
        let mut widgets = Vec::new();
        let mut has_clock = false;
        for id in self.layout.buttons() {
            attempted.insert(id.as_str());
            let mut button = self.resolve(id, files);
            report.references.append(&mut button.targets);
            has_clock |= button.source == Some(Source::Clock);
            if let Some(widget) = self.provider(id, button, report, None) {
                widgets.push(widget);
            }
        }
        let mut auxiliary = vec![];
        let visible = self.layout.styles.bar["clock"]["visible"] != false;
        let replaced = !self.layout.clock_placed && has_clock;
        if visible && !replaced {
            attempted.insert("bar.clock");
            let bindings = &self.layout.clock;
            report.references.extend(self.popup_targets(
                "bar.clock",
                bindings.value(),
                &bindings.root().at("bar.clock"),
            ));
            auxiliary.extend(clock);
        }

        let activities: BTreeMap<_, _> = self
            .layout
            .activities()
            .map(|r| (&r.instance, &r.site))
            .collect();
        let mut targets = BTreeMap::<String, Vec<Site>>::new();
        for r in &report.references {
            if matches!(r.kind, ReferenceKind::Popup { .. }) {
                targets
                    .entry(r.instance.clone())
                    .or_default()
                    .push(r.site.clone());
            }
        }
        for id in targets
            .keys()
            .chain(activities.keys().copied())
            .collect::<BTreeSet<_>>()
        {
            // Workspaces have a placement without a provider. The implicit
            // clock has a provider without an explicit placement.
            if !attempted.contains(id.as_str()) {
                let site = activities
                    .get(id)
                    .map(|&site| ("activity", site))
                    .or_else(|| {
                        targets
                            .get(id)
                            .and_then(|sites| sites.first())
                            .map(|site| ("popup target", site))
                    });
                if let Some(widget) = self.provider(id, self.resolve(id, files), report, site) {
                    auxiliary.push(widget);
                }
            }
        }
        let providers = widgets.iter().chain(&auxiliary);
        let mut audio = Vec::new();
        for widget in providers {
            let id = &widget.id;
            if let Some(site) = activities.get(id)
                && !matches!(
                    widget.source,
                    Source::Media | Source::Timer | Source::Stopwatch
                )
                && !widget.settings.contains_key("activity")
            {
                report.record(Failure::Activity(id.clone()), site.error(format!("dynamic activity '{id}' needs media, timer, stopwatch or a custom activity definition")));
            }
            if let Some(sites) = targets.get(id)
                && let Err(error) = widget.require_popup(sites)
            {
                report.record(Failure::Popup(id.clone()), error);
            }
            if widget.source == Source::Audio {
                audio.push(id.clone());
            }
        }
        if audio.len() > 1 {
            report.record(
                Failure::MultipleAudio(audio),
                anyhow::anyhow!("only one audio control is supported"),
            );
        }
        let mut layout = self.layout;
        if replaced && visible {
            layout.islands.retain(|island| island["id"] != "bar.clock");
        }
        for reference in &layout.references {
            if !matches!(reference.kind, ReferenceKind::Feedback) {
                continue;
            }
            let id = &reference.instance;
            let site = &reference.site;
            // An unresolved button already has a diagnostic. Its feedback
            // capability can only be checked after the provider loads.
            if layout.buttons().any(|name| name == id) && !report.instances.contains_key(id) {
                continue;
            }
            if !widgets.iter().any(|w| {
                w.id == *id
                    && matches!(
                        w.source,
                        Source::Audio | Source::Brightness | Source::NightLight
                    )
            }) {
                report.record(Failure::Feedback(id.clone()), site.error(format!("dynamic feedback {id} must reference a placed audio, brightness or night-light widget")));
            }
        }
        Configuration {
            profile: layout.profile,
            theme: layout.styles.theme,
            bar: layout.styles.bar,
            islands: layout.islands,
            auxiliary,
            widgets,
            trackpad_speed: layout.trackpad_speed,
            reduced: layout.reduced,
        }
    }
}

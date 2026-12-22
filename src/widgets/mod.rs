mod asset;
mod catalogue;
mod change;
pub use catalogue::{DefinitionInfo, Listing, Lookup, catalogue, entries, lookup};
pub use change::{Assessment, ChangeProblem, Usage, WidgetChange, usage, validate_widget_change};
mod controls;
mod files;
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
    rc::Rc,
};

#[derive(Serialize)]
pub struct Widget {
    pub id: String,
    source: Source,
    #[serde(flatten)]
    settings: Object,
}

#[derive(Debug, Eq, PartialEq)]
struct AssetError {
    site: Site,
    reason: &'static str,
    affected_by: Option<String>,
    path: PathBuf,
}

impl std::fmt::Display for AssetError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: {} {}", self.site, self.reason, self.path.display())
    }
}

impl std::error::Error for AssetError {}

struct CheckedDefinition {
    file: DefinitionFile,
    doc: Document,
}

impl CheckedDefinition {
    fn check(id: &str, (file, doc): (DefinitionFile, Document)) -> Result<Self> {
        DEFINITION.check(&doc, id)?;
        Ok(Self { file, doc })
    }
}

impl Widget {
    pub fn commands(&self) -> impl Iterator<Item = (String, &Value)> {
        package::COMMANDS
            .into_iter()
            .chain([("power_command", false), ("profile_command", false)])
            .filter_map(|(key, setter)| {
                let value = self.settings.get(key)?;
                let args = if setter { value.get("set")? } else { value };
                args.is_array().then(|| {
                    let name = if setter {
                        format!("{key}.set")
                    } else {
                        key.to_owned()
                    };
                    (name, args)
                })
            })
    }

    pub fn interaction(&self, gesture: &str) -> Option<&str> {
        self.settings.get("interactions")?.get(gesture)?.as_str()
    }

    pub fn popup_qml(&self) -> Option<&str> {
        self.settings.get("popup")?.get("qml")?.as_str()
    }

    pub fn activity_qml(&self) -> Option<&str> {
        self.settings.get("activity")?.get("qml")?.as_str()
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
    values: settings::Values,
    source: Option<Source>,
    targets: Vec<Reference>,
    assets: Vec<Reference>,
    asset_errors: Vec<anyhow::Error>,
    provider: Result<Resolved>,
    definition_error: Option<anyhow::Error>,
}

struct Resolved {
    declared: Option<BTreeMap<PathBuf, bool>>,
    path: PathBuf,
    widget: Widget,
    metadata: Option<Object>,
    definition_id: String,
    setting_definitions: Object,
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
    fn from_result(id: &str, result: Result<Resolved>) -> Self {
        match result {
            Ok(found) => Self::Resolved {
                path: found.path,
                definition_id: found.definition_id,
                setting_definitions: found.setting_definitions,
                metadata: found.metadata,
                settings: Box::new(found.widget),
            },
            Err(error) => Self::invalid(id, error),
        }
    }

    fn invalid(id: &str, cause: anyhow::Error) -> Self {
        Self::Invalid {
            error: LayoutError {
                context: None,
                failure: Failure::Provider(id.into()),
                cause,
            },
        }
    }
}

pub fn valid_widget_id(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .enumerate()
            .all(|(i, b)| b.is_ascii_lowercase() || b.is_ascii_digit() || i > 0 && b == b'-')
}

pub(crate) struct Analysis {
    pub inspection: Inspection,
    pub outcome: Outcome,
}

struct Providers {
    widgets: Vec<Widget>,
    auxiliary: Vec<Widget>,
    dormant: Vec<Widget>,
    attempted: BTreeSet<String>,
    replaced_clock: bool,
}

#[derive(Clone, Copy)]
pub(crate) enum View<'a> {
    Active,
    Lookup(&'a str),
    Check,
    Package,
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
        packages: Option<Rc<files::PackageFiles>>,
    },
    Single {
        id: String,
        file: DefinitionFile,
        definition: Document,
        temporary: Vec<String>,
    },
}

impl Library {
    fn roots(layout: &Path, defaults: &Path) -> [PathBuf; 2] {
        [layout.with_file_name("widgets"), defaults.join("widgets")]
    }

    fn directories(
        layout: &Path,
        defaults: &Path,
        packages: Option<Rc<files::PackageFiles>>,
    ) -> Self {
        Self::Directories {
            roots: Self::roots(layout, defaults),
            packages,
        }
    }

    fn packages(&self) -> Option<&files::PackageFiles> {
        match self {
            Self::Directories { packages, .. } => packages.as_deref(),
            _ => None,
        }
    }

    fn load(&self, id: &str, files: &mut Files) -> Result<(DefinitionFile, Document)> {
        match self {
            Self::Single {
                id: only,
                file,
                definition,
                ..
            } => {
                ensure!(
                    only == id,
                    "standalone widget '{only}' needs another widget '{id}'"
                );
                Ok((file.clone(), definition.clone()))
            }
            Self::Directories { roots, packages } => {
                let file = match packages.as_ref().and_then(|tree| tree.candidate(id)) {
                    Some(path) => DefinitionFile::standalone(path, files)?.1,
                    None => DefinitionFile::find(roots, id, files)?,
                };
                let definition = file.read()?;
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

    pub fn standalone(
        path: &Path,
        theme_source: &str,
        files: &mut Files,
        overrides: &[String],
        read: impl FnOnce(&Path) -> Result<Document>,
    ) -> Result<Self> {
        let (id, file) = DefinitionFile::standalone(path, files)?;
        let definition = read(&file.path)?;
        let layout = Layout::preview(&file.path, &id, &definition, theme_source, files)?;
        Ok(Self::new(
            Library::Single {
                id,
                file,
                definition,
                temporary: overrides.to_vec(),
            },
            layout,
        ))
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
        let mut values = settings::Values::default();
        let mut overrides = match self.layout.overrides.section(name) {
            Ok(overrides) => overrides,
            Err(error) => {
                return Resolution {
                    values,
                    source: None,
                    targets: Vec::new(),
                    assets: Vec::new(),
                    asset_errors: Vec::new(),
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
        let loaded = self.load(id, reference.is_some(), files).map_err(|error| {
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
        let mut paths = asset::WidgetFiles::new(files, &self.library, name, id);
        let invalid_name = reference.is_some() && !valid_widget_id(name);
        let mut definition_error = None;
        let provider = match loaded {
            Ok((file, mut doc)) => {
                let validation = if invalid_name {
                    Err(anyhow::anyhow!("invalid widget ID '{name}'"))
                } else {
                    DEFINITION.check(&doc, id)
                };
                match validation {
                    Ok(()) => self.build(
                        CheckedDefinition { file, doc },
                        overrides,
                        &mut paths,
                        &mut values,
                    ),
                    Err(error) => {
                        doc.apply_overrides(overrides);
                        paths.bind(Some(&file), &doc);
                        Err(error)
                    }
                }
            }
            Err(error) => {
                paths.bind(None, &overrides);
                if invalid_name {
                    definition_error = Some(error);
                    Err(anyhow::anyhow!("invalid widget ID '{name}'"))
                } else {
                    Err(error)
                }
            }
        };
        let assets = std::mem::take(&mut paths.references);
        let asset_errors = paths.remaining_errors();
        Resolution {
            values,
            source,
            targets,
            assets,
            asset_errors,
            provider,
            definition_error,
        }
    }

    fn load(
        &self,
        id: &str,
        explicit: bool,
        files: &mut Files,
    ) -> Result<(DefinitionFile, Document)> {
        self.library.load(id, files).map_err(|mut error| {
            if let Some(missing) = error.downcast_mut::<package::MissingDefinition>()
                && let Library::Directories { roots, .. } = &self.library
            {
                let candidates = self
                    .candidates
                    .get_or_init(|| Candidates::new(roots, &self.layout));
                let closest = |names: &BTreeSet<String>| {
                    crate::config::closest(id, names.iter().map(String::as_str)).map(str::to_owned)
                };
                missing.suggestion = if explicit {
                    closest(&candidates.definitions).map(WidgetSuggestion::Definition)
                } else {
                    closest(&candidates.instances).map(WidgetSuggestion::Instance)
                };
            }
            error
        })
    }

    fn checked_definition(&self, id: &str, files: &mut Files) -> Result<CheckedDefinition> {
        CheckedDefinition::check(id, self.load(id, true, files)?)
    }

    fn definition(&self, id: &str) -> Result<Resolved> {
        let mut files = Files::new();
        let loaded = self.checked_definition(id, &mut files)?;
        self.defaults(id, loaded)
    }

    fn defaults(&self, id: &str, checked: CheckedDefinition) -> Result<Resolved> {
        self.build(
            checked,
            self.layout.overrides.empty(),
            &mut asset::WidgetFiles::new(&mut Files::new(), &self.library, id, id),
            &mut settings::Values::default(),
        )
    }

    fn build(
        &self,
        CheckedDefinition {
            file,
            doc: mut definition,
        }: CheckedDefinition,
        mut overrides: Document,
        files: &mut asset::WidgetFiles,
        values: &mut settings::Values,
    ) -> Result<Resolved> {
        let name = files.instance;
        let id = files.definition;
        let prepared = (|| -> Result<_> {
            let metadata = definition
                .take("metadata")
                .map(|node| node.into_mapping().map(|doc| doc.into_value()))
                .transpose()?;
            let temporary = match &self.library {
                Library::Single { temporary, .. } => temporary.as_slice(),
                Library::Directories { .. } => &[],
            };
            *values = settings::resolve(name, id, &mut definition, &mut overrides, temporary)?;
            let appearance = self.layout.styles.widget(name, &definition, &overrides)?;
            let choices = icons::resolve(name, [&overrides, &definition], files)?;

            Ok((metadata, appearance, choices))
        })();
        let mut effective = definition;
        effective.apply_overrides(overrides);
        files.bind(Some(&file), &effective);
        let (metadata, mut appearance, choices) = prepared?;
        // A shared popup style must never create a popup on its own.
        let implicit_style = if effective.value().contains_key("popup") {
            None
        } else {
            appearance.take("popup")
        };
        effective.overlay(appearance);
        let origin = effective.root().at(name).widget(&file.path);
        let mut settings = effective.value().clone();
        file.resolve_commands(&mut settings, &origin, values, files)?;
        if !values.data().is_empty() {
            settings.insert("settings".into(), Value::Object(values.data().clone()));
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
        for (key, kind) in asset::COMPONENTS {
            let Some(section) = widget.settings.get_mut(key) else {
                continue;
            };
            let Some(qml) = section["qml"].as_str() else {
                continue;
            };
            let field = origin.child(key).child("qml");
            section["qml"] = files.required(&field, qml, kind)?.1.into();
        }
        Ok(Resolved {
            declared: files.declared.take(),
            path: file.path,
            definition_id: id.to_owned(),
            setting_definitions: std::mem::take(&mut values.declarations),
            metadata,
            widget,
        })
    }

    fn definition_names(&self) -> BTreeSet<String> {
        match &self.library {
            Library::Directories { roots, .. } => DefinitionFile::discover(roots),
            Library::Single { .. } => BTreeSet::new(),
        }
    }

    fn provider(
        &self,
        id: &str,
        resolution: Resolution,
        report: &mut Inspection,
    ) -> Option<Widget> {
        report.references.extend(resolution.assets);
        for error in resolution.asset_errors {
            report.record(Failure::Provider(id.into()), error);
        }
        let instance = self.instance(id, resolution.values);
        match resolution.provider {
            Ok(found) => {
                if let (Some(input), Some(declared)) = (&mut report.standalone, found.declared) {
                    input.assets = declared;
                }
                if !found.setting_definitions.is_empty() {
                    report
                        .declarations
                        .entry(found.definition_id.clone())
                        .or_insert(found.setting_definitions);
                }
                let instance = Instance {
                    metadata: found.metadata,
                    ..instance
                };
                report.instances.insert(id.into(), instance);
                Some(found.widget)
            }
            Err(cause) => {
                report.incomplete.insert(id.into(), instance);
                report.record(Failure::Provider(id.into()), cause);
                if let Some(error) = resolution.definition_error {
                    report.record(Failure::Provider(id.into()), error);
                }
                None
            }
        }
    }

    // A snapshot exposes one primary error. Inspection retains every
    // independently established failure, including those across providers.
    pub(crate) fn analyze(self, files: &mut Files, view: View) -> Analysis {
        let mut inspection = self.layout_references();
        if let Library::Single {
            id,
            file,
            definition: doc,
            ..
        } = &self.library
        {
            inspection.standalone = Some(Standalone {
                id: id.clone(),
                definition: DefinitionInfo::from_document(file, doc),
                packaged: file.packaged,
                palette_file: self.layout.styles.palette_file.clone(),
                assets: BTreeMap::new(),
            });
        }
        let providers = self.providers(files, &mut inspection, view);
        let outcome = match inspection.errors.first() {
            Some(error) => Outcome::Error(error.to_string()),
            None => Outcome::Config(Box::new(self.configuration(providers))),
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

    fn providers(&self, files: &mut Files, report: &mut Inspection, view: View) -> Providers {
        let providers = self.collect(files, report, view);
        self.validate(&providers, report, view);
        providers
    }

    fn collect(&self, files: &mut Files, report: &mut Inspection, view: View) -> Providers {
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

        for id in self.layout.buttons() {
            attempted.insert(id.clone());
            let mut button = self.resolve(id, files);
            report.references.append(&mut button.targets);
            if button.source == Some(Source::Clock) {
                report
                    .clock_buttons
                    .insert(self.layout.definition_id(id).to_owned());
            }
            if let Some(widget) = self.provider(id, button, report) {
                widgets.push(widget);
            }
        }
        let mut auxiliary = vec![];
        let visible = self.layout.styles.bar["clock"]["visible"] != false;
        let replaced = !self.layout.clock_placed && !report.clock_buttons.is_empty();
        if visible && !replaced {
            attempted.insert("bar.clock".into());
            let bindings = &self.layout.clock;
            report.references.extend(self.popup_targets(
                "bar.clock",
                bindings.value(),
                &bindings.root().at("bar.clock"),
            ));
            auxiliary.extend(clock);
        }

        let mut saved_shortcuts = Vec::new();
        for id in report
            .references
            .iter()
            .filter(|r| matches!(r.kind, ReferenceKind::Popup { .. }))
            .map(|r| r.instance.clone())
            .chain(self.layout.activities().map(|r| r.instance.clone()))
            .collect::<BTreeSet<_>>()
        {
            // Workspaces have a placement without a provider. The implicit
            // clock has a provider without an explicit placement.
            if !attempted.contains(id.as_str()) {
                let mut resolution = self.resolve(&id, files);
                // Auxiliary providers have no button. Keep their bindings for
                // package inspection without activating more runtime providers.
                if !Layout::is_bar_element(&id) {
                    saved_shortcuts.append(&mut resolution.targets);
                }
                auxiliary.extend(self.provider(&id, resolution, report));
            }
        }

        let mut dormant = Vec::new();
        if matches!(view, View::Package | View::Check) {
            let active = report.references.len();
            let roots = self.saved_roots(report, saved_shortcuts);
            if matches!(view, View::Package) {
                dormant = self.follow_saved(report, roots, true);
            } else {
                self.follow_saved(report, roots, false);
                report.saved = report.references.split_off(active);
            }
        }
        Providers {
            widgets,
            auxiliary,
            dormant,
            attempted,
            replaced_clock: replaced && visible,
        }
    }

    fn validate(&self, providers: &Providers, report: &mut Inspection, view: View) {
        let Providers {
            widgets,
            auxiliary,
            dormant,
            attempted,
            ..
        } = providers;
        let activities: BTreeMap<_, _> = self
            .layout
            .activities()
            .map(|r| (&r.instance, &r.site))
            .collect();
        let focus = if let View::Lookup(id) = view {
            Some(id)
        } else {
            None
        };
        let targets = report.popup_sites(focus);
        if matches!(view, View::Package) {
            for (target, sites) in &targets {
                if Layout::is_bar_element(target)
                    && !attempted.contains(target)
                    && report.details(target).is_none()
                {
                    report.record(
                        Failure::Popup(target.clone()),
                        sites[0]
                            .error(format!("popup target '{target}' has no available provider"))
                            .with_related(&sites[1..]),
                    );
                }
            }
        }

        // Incoming gestures are complete only after all buttons have been
        // inspected. Keep the provider's cause independent of its callers.
        for problem in &mut report.errors {
            let Failure::Provider(id) = &problem.failure else {
                continue;
            };
            let sites = targets.get(id).map_or(&[][..], Vec::as_slice);
            let context = if focus.is_some()
                && let Some((first, rest)) = sites.split_first()
            {
                Some(
                    first
                        .error(format!("popup target '{id}'"))
                        .with_related(rest),
                )
            } else if attempted.contains(id) {
                None
            } else if let Some(site) = activities.get(id) {
                Some(site.error(format!("activity '{id}'")))
            } else {
                sites
                    .first()
                    .map(|site| site.error(format!("popup target '{id}'")))
            };
            problem.context = context.map(Box::new);
        }
        let providers = widgets.iter().chain(auxiliary);
        let mut audio = Vec::new();
        for widget in providers {
            let id = &widget.id;
            if let Some(site) = activities.get(id)
                && !matches!(
                    widget.source,
                    Source::Media
                        | Source::Timer
                        | Source::Stopwatch
                        | Source::Recording
                        | Source::Microphone
                        | Source::Camera
                )
                && !widget.settings.contains_key("activity")
            {
                report.record(Failure::Activity(id.clone()), site.error(format!("dynamic activity '{id}' needs camera, media, microphone, recording, timer, stopwatch or a custom activity definition")));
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
        for widget in dormant {
            if let Some(sites) = targets.get(&widget.id)
                && let Err(error) = widget.require_popup(sites)
            {
                report.record(Failure::Popup(widget.id.clone()), error);
            }
        }
        if audio.len() > 1 {
            report.record(
                Failure::MultipleAudio(audio),
                anyhow::anyhow!("only one audio control is supported"),
            );
        }
        for reference in &self.layout.references {
            if !matches!(reference.kind, ReferenceKind::Feedback) {
                continue;
            }
            let id = &reference.instance;
            let site = &reference.site;
            // An unresolved button already has a diagnostic. Its feedback
            // capability can only be checked after the provider loads.
            if self.layout.buttons().any(|name| name == id) && !report.instances.contains_key(id) {
                continue;
            }
            if !widgets.iter().any(|w| {
                w.id == *id
                    && matches!(
                        w.source,
                        Source::Audio | Source::Brightness | Source::NightLight | Source::Weather
                    )
            }) {
                report.record(Failure::Feedback(id.clone()), site.error(format!("dynamic feedback {id} must reference a placed audio, brightness, night-light or weather widget")));
            }
        }
    }

    fn configuration(self, providers: Providers) -> Configuration {
        let mut layout = self.layout;
        if providers.replaced_clock {
            layout.islands.retain(|island| island["id"] != "bar.clock");
        }
        Configuration {
            profile: layout.profile,
            theme: layout.styles.theme,
            bar: layout.styles.bar,
            islands: layout.islands,
            auxiliary: providers.auxiliary,
            widgets: providers.widgets,
            trackpad_speed: layout.trackpad_speed,
            reduced: layout.reduced,
        }
    }
}

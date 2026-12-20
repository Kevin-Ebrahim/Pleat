use super::*;

pub use settings::Origin;

pub struct Standalone {
    pub id: String,
    pub definition: DefinitionInfo,
    pub packaged: bool,
    pub palette_file: Option<PathBuf>,
    pub assets: BTreeMap<PathBuf, bool>,
}

pub struct Instance {
    pub metadata: Option<Object>,
    pub definition: String,
    pub settings: Object,
    pub overrides: Object,
    pub origins: BTreeMap<String, Origin>,
}

#[derive(Clone, Serialize)]
#[serde(tag = "role", rename_all = "lowercase")]
pub enum ReferenceKind {
    Button {
        island: String,
        position: String,
        index: usize,
    },
    Activity {
        island: String,
        side: Option<String>,
        index: usize,
    },
    Feedback,
    DefinitionUse,
    Override,
    Asset {
        path: PathBuf,
    },
    Popup {
        from: String,
        gesture: String,
    },
}

impl ReferenceKind {
    pub(crate) fn placement_island(&self) -> Option<&str> {
        match self {
            Self::Button { island, .. } | Self::Activity { island, .. } => Some(island),
            _ => None,
        }
    }

    fn needs_provider(&self) -> bool {
        self.placement_island().is_some() || matches!(self, Self::Popup { .. })
    }
}

#[derive(Clone)]
pub struct Reference {
    pub instance: String,
    pub definition: String,
    pub kind: ReferenceKind,
    pub site: Site,
}

#[derive(Clone, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum WidgetSuggestion {
    Instance(String),
    Definition(String),
}

impl WidgetSuggestion {
    pub fn name(&self) -> &str {
        match self {
            Self::Instance(name) | Self::Definition(name) => name,
        }
    }
}

#[derive(Debug)]
pub enum Failure {
    Layout,
    Provider(String),
    Activity(String),
    Popup(String),
    Feedback(String),
    MultipleAudio(Vec<String>),
}

// Keep the complete cause, including the validator's location and any
// structured setting rejection. Only the terminal groups related failures.
#[derive(Debug)]
pub struct LayoutError {
    pub failure: Failure,
    pub(super) context: Option<Box<crate::config::Diagnostic>>,
    pub(super) cause: anyhow::Error,
}

pub fn render_error(
    error: &anyhow::Error,
    path: impl Fn(&Path) -> String,
    legacy: impl Fn(String) -> String,
) -> String {
    use crate::config::{Diagnostic, FileContext};
    error
        .chain()
        .map(|part| {
            if let Some(diagnostic) = part.downcast_ref::<Diagnostic>() {
                diagnostic.render(|site| {
                    format!("{}: line {}: {}", path(&site.file), site.line, site.path)
                })
            } else if let Some(missing) = part.downcast_ref::<AssetError>() {
                let site = &missing.site;
                format!(
                    "{}: line {}: {}: {} {}",
                    path(&site.file),
                    site.line,
                    site.path,
                    missing.reason,
                    path(&missing.path)
                )
            } else if let Some(context) = part.downcast_ref::<FileContext>() {
                context.render(&path)
            } else if let Some(conflict) = part.downcast_ref::<package::AmbiguousDefinition>() {
                conflict.render(&path)
            } else {
                legacy(part.to_string())
            }
        })
        .collect::<Vec<_>>()
        .join(": ")
}

impl LayoutError {
    pub fn render(
        &self,
        path: impl Fn(&Path) -> String,
        legacy: impl Fn(String) -> String,
    ) -> String {
        let reason = render_error(&self.cause, &path, legacy);
        if let Some(context) = &self.context {
            let at = context.render(|s| format!("{}: line {}: {}", path(&s.file), s.line, s.path));
            format!("{at}: {reason}")
        } else {
            reason
        }
    }

    pub(super) fn same_cause(&self, other: &Self) -> bool {
        use crate::config::Diagnostic;
        if let Some(a) = self.cause.downcast_ref::<AssetError>() {
            return Some(a) == other.cause.downcast_ref::<AssetError>();
        }
        matches!((self.cause.downcast_ref::<Diagnostic>(), other.cause.downcast_ref::<Diagnostic>()),
            (Some(a), Some(b)) if a.site == b.site && a.message == b.message
                && a.rejection.is_none() && b.rejection.is_none())
    }

    pub fn missing_definition(&self) -> Option<&str> {
        self.cause
            .downcast_ref::<package::MissingDefinition>()
            .map(|missing| missing.id.as_str())
    }

    pub fn suggestion(&self) -> Option<&WidgetSuggestion> {
        self.cause
            .downcast_ref::<package::MissingDefinition>()?
            .suggestion
            .as_ref()
    }

    pub fn rejected_setting(&self) -> Option<&settings::RejectedSetting> {
        self.cause.chain().find_map(|part| {
            part.downcast_ref::<crate::config::Diagnostic>()?
                .rejection
                .as_deref()
        })
    }

    pub fn source_location(&self) -> Option<(&Path, usize)> {
        if let Some(site) = self.site() {
            return Some((&site.file, site.line));
        }
        if let Some(asset) = self.cause.downcast_ref::<AssetError>() {
            return Some((&asset.site.file, asset.site.line));
        }
        self.cause
            .downcast_ref::<crate::config::FileContext>()?
            .yaml_location()
    }

    pub fn site(&self) -> Option<&Site> {
        if let Some(context) = &self.context {
            return Some(&context.site);
        }
        self.cause
            .downcast_ref::<crate::config::Diagnostic>()
            .map(|diagnostic| &diagnostic.site)
    }
}

impl std::fmt::Display for LayoutError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        if let Some(context) = &self.context {
            write!(f, "{context}: ")?;
        }
        write!(f, "{:#}", self.cause)
    }
}

// The catalogue's JSON error remains a single string.
impl Serialize for LayoutError {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.collect_str(self)
    }
}

#[derive(Serialize, serde::Deserialize)]
pub struct Excerpt {
    pub file: PathBuf,
    pub line: usize,
    pub text: String,
}

#[derive(Default)]
pub struct Inspection {
    pub excerpt: Option<Excerpt>,
    pub standalone: Option<Standalone>,
    pub profile: Option<String>,
    pub islands: usize,
    pub buttons: usize,
    pub activities: usize,
    pub references: Vec<Reference>,
    pub(crate) saved: Vec<Reference>,
    pub(crate) clock_buttons: BTreeSet<String>,
    pub instances: BTreeMap<String, Instance>,
    pub(crate) incomplete: BTreeMap<String, Instance>,
    pub(crate) declarations: BTreeMap<String, Object>,
    pub errors: Vec<LayoutError>,
}

impl Inspection {
    // The standalone placement is synthetic. Keep it in the public snapshot
    // error for compatibility, but show the author's declaration in the CLI.
    pub(crate) fn attach_source(&mut self, file: PathBuf, source: &str) {
        let Some(problem) = self.errors.first_mut() else {
            return;
        };
        if let Failure::Provider(id) = &problem.failure
            && self
                .standalone
                .as_ref()
                .is_some_and(|input| &input.id == id)
        {
            problem.context = None;
        }
        if let Some((path, line)) = problem.source_location()
            && path == file
            && let Some(text) = source.lines().nth(line.saturating_sub(1))
        {
            self.excerpt = Some(Excerpt {
                file,
                line,
                text: text.to_owned(),
            });
        }
    }

    // Only complete providers belong to the runtime instance map.
    pub fn details(&self, id: &str) -> Option<&Instance> {
        self.instances.get(id).or_else(|| self.incomplete.get(id))
    }

    pub(crate) fn record(&mut self, failure: Failure, cause: impl Into<anyhow::Error>) {
        self.errors.push(LayoutError {
            failure,
            context: None,
            cause: cause.into(),
        });
    }

    pub fn missing_definitions(&self) -> BTreeSet<&str> {
        self.errors
            .iter()
            .filter_map(LayoutError::missing_definition)
            .collect()
    }

    pub(crate) fn validate(self) -> Result<()> {
        match self.errors.into_iter().next() {
            Some(problem) => Err(match problem.context {
                Some(context) => problem.cause.context(*context),
                None => problem.cause,
            }),
            None => Ok(()),
        }
    }

    pub fn active_instances(&self) -> impl Iterator<Item = (&str, &Instance)> {
        let mut seen = BTreeSet::new();
        self.references.iter().filter_map(move |r| {
            if !r.kind.needs_provider() || !seen.insert(&r.instance) {
                return None;
            }
            Some((r.instance.as_str(), self.instances.get(&r.instance)?))
        })
    }

    // Reference identity survives failed construction. Resolve the definition
    // before grouping an instance's placements and incoming gestures.
    pub fn users_of(&self, id: &str) -> BTreeSet<&str> {
        self.references_to(id)
            .map(|r| r.instance.as_str())
            .collect()
    }

    pub fn instance_names(&self) -> BTreeMap<&str, &str> {
        self.references
            .iter()
            .filter(|r| {
                !Layout::is_bar_element(&r.instance) && !matches!(r.kind, ReferenceKind::Feedback)
            })
            .map(|r| (r.instance.as_str(), r.definition.as_str()))
            .collect()
    }

    pub fn requires_provider(&self, id: &str) -> bool {
        self.references
            .iter()
            .any(|r| r.instance == id && r.kind.needs_provider())
    }

    pub fn problems_for(&self, id: &str) -> impl Iterator<Item = &LayoutError> {
        self.errors
            .iter()
            .filter(move |error| self.affects(error, id))
    }

    pub(super) fn affects(&self, error: &LayoutError, id: &str) -> bool {
        match &error.failure {
            Failure::Layout => false,
            Failure::Activity(name) | Failure::Feedback(name) => name == id,
            Failure::MultipleAudio(names) => names.iter().any(|name| name == id),
            Failure::Provider(name) | Failure::Popup(name) => {
                name == id
                    || self
                        .incoming_shortcuts(name)
                        .any(|r| matches!(&r.kind, ReferenceKind::Popup { from, .. } if from == id))
            }
        }
    }

    // Keep the set of targets fixed. Only the diagnostic sites depend on
    // whether lookup selected a sender, a target or its missing definition.
    pub(super) fn popup_sites(&self, focus: Option<&str>) -> BTreeMap<String, Vec<Site>> {
        let mut all = BTreeMap::<String, Vec<Site>>::new();
        let mut sent = BTreeMap::<String, Vec<Site>>::new();
        for r in &self.references {
            if let ReferenceKind::Popup { from, .. } = &r.kind {
                all.entry(r.instance.clone())
                    .or_default()
                    .push(r.site.clone());
                if focus == Some(from) && from != &r.instance && from != &r.definition {
                    sent.entry(r.instance.clone())
                        .or_default()
                        .push(r.site.clone());
                }
            }
        }
        all.extend(sent);
        all
    }

    pub fn placements_of(&self, id: &str) -> impl Iterator<Item = &Reference> {
        self.references
            .iter()
            .filter(move |r| r.instance == id && r.kind.placement_island().is_some())
    }

    pub fn incoming_shortcuts(&self, id: &str) -> impl Iterator<Item = &Reference> {
        self.references
            .iter()
            .filter(move |r| r.instance == id && matches!(r.kind, ReferenceKind::Popup { .. }))
    }

    pub fn references_to(&self, definition: &str) -> impl Iterator<Item = &Reference> {
        self.references
            .iter()
            .filter(move |r| r.definition == definition)
    }

    // Saved bindings do not affect runtime validity or its file watches.
    pub fn missing_unplaced(
        &self,
        layout: &Path,
        defaults: &Path,
    ) -> Vec<(&Reference, Option<String>)> {
        let roots = Library::roots(layout, defaults);
        let mut names = None;
        let mut warnings = Vec::new();
        let missing = self.missing_definitions();
        let aliases = self
            .references
            .iter()
            .filter(|r| matches!(r.kind, ReferenceKind::DefinitionUse));
        for alias in aliases.chain(&self.saved) {
            if Layout::is_bar_element(&alias.definition)
                || self.references.iter().any(|r| {
                    r.instance == alias.instance
                        && r.definition == alias.definition
                        && r.kind.needs_provider()
                })
            {
                continue;
            }
            if missing.contains(alias.definition.as_str())
                || DefinitionFile::find(&roots, &alias.definition, &mut Files::new())
                    .is_err_and(|error| error.is::<package::MissingDefinition>())
            {
                let available = names.get_or_insert_with(|| DefinitionFile::candidates(&roots));
                let hint =
                    crate::config::closest(&alias.definition, available.iter().map(String::as_str))
                        .map(str::to_owned);
                warnings.push((alias, hint));
            }
        }
        warnings
    }
}

// Detail views can still inspect valid instances when another provider failed.
pub fn inspect(path: &Path, defaults: &Path, profile: Option<&str>) -> Result<Inspection> {
    let mut files = Files::new();
    let catalog = Catalog::open(path, defaults, &mut files, profile, &mut None)?;
    Ok(catalog.inspect(&mut files))
}

impl Catalog {
    pub(super) fn inspect(&self, files: &mut Files) -> Inspection {
        let mut report = self.layout_references();
        self.providers(files, &mut report, View::Active);
        report
    }

    pub(super) fn layout_references(&self) -> Inspection {
        let layout = &self.layout;
        Inspection {
            profile: Some(layout.profile.clone().unwrap_or_else(|| "base".into())),
            islands: layout.explicit_islands,
            buttons: layout.explicit_buttons,
            activities: layout.activities().count(),
            references: layout.references.clone(),
            ..Default::default()
        }
    }

    pub(super) fn saved_roots(
        &self,
        report: &mut Inspection,
        shortcuts: Vec<Reference>,
    ) -> BTreeSet<String> {
        let mut pending = BTreeSet::new();
        for name in self.layout.overrides.value().keys() {
            if !Layout::is_bar_element(name) {
                self.saved_reference(name, report);
                pending.insert(name.clone());
            }
        }
        pending.extend(shortcuts.iter().map(|r| r.instance.clone()));
        report.references.extend(shortcuts);
        pending
    }

    pub(super) fn follow_saved(
        &self,
        report: &mut Inspection,
        mut pending: BTreeSet<String>,
        validate: bool,
    ) -> Vec<Widget> {
        let mut visited = BTreeSet::new();
        let mut dormant = Vec::new();
        let mut definitions = BTreeMap::new();
        let mut files = Files::new();
        while let Some(name) = pending.pop_first() {
            if Layout::is_bar_element(&name)
                || report.details(&name).is_some()
                || !visited.insert(name.clone())
            {
                continue;
            }
            let outgoing = if validate {
                let mut resolution = self.resolve(&name, &mut files);
                let targets = std::mem::take(&mut resolution.targets);
                dormant.extend(self.provider(&name, resolution, report));
                targets
            } else {
                // Human check needs only bindings for unplaced warnings.
                let id = self.layout.definition_id(&name);
                let definition = definitions
                    .entry(id.to_owned())
                    .or_insert_with(|| self.library.load(id, &mut files).ok());
                let Ok(overrides) = self.layout.overrides.section(&name) else {
                    continue;
                };
                self.shortcuts(&name, definition.as_ref(), &overrides)
            };
            pending.extend(outgoing.iter().map(|r| r.instance.clone()));
            report.references.extend(outgoing);
        }
        dormant
    }

    pub(super) fn shortcuts(
        &self,
        name: &str,
        loaded: Option<&(DefinitionFile, Document)>,
        overrides: &Document,
    ) -> Vec<Reference> {
        let Some((file, definition)) =
            loaded.filter(|(_, d)| d.value().contains_key("interactions"))
        else {
            let origin = overrides.root().at(format!("widgets.{name}"));
            return self.popup_targets(name, overrides.value(), &origin);
        };
        // Use the provider's merge rules and winning source sites, even if
        // an unrelated setting or asset prevents constructing the widget.
        let mut bindings = definition.only("interactions");
        bindings.apply_overrides(overrides.only("interactions"));
        let origin = bindings.root().at(name).widget(&file.path);
        self.popup_targets(name, bindings.value(), &origin)
    }

    pub(super) fn popup_targets(
        &self,
        from: &str,
        settings: &Object,
        origin: &Field,
    ) -> Vec<Reference> {
        let mut targets = Vec::new();
        if let Some(bindings) = settings.get("interactions").and_then(Value::as_object) {
            for (gesture, binding) in bindings {
                if matches!(gesture.as_str(), "left" | "middle" | "right")
                    && let Some(id) = binding.as_str().and_then(|s| s.strip_prefix("popup:"))
                    && !id.is_empty()
                {
                    targets.push(Reference {
                        instance: id.into(),
                        definition: self.layout.definition_id(id).into(),
                        kind: ReferenceKind::Popup {
                            from: from.into(),
                            gesture: gesture.clone(),
                        },
                        site: origin.child("interactions").child(gesture).site(),
                    });
                }
            }
        }
        targets
    }

    pub(super) fn instance(&self, id: &str, values: settings::Values) -> Instance {
        let (settings, origins) = values.into_parts(id, &self.layout.resets);
        let mut overrides = self
            .layout
            .overrides
            .value()
            .get(id)
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        overrides.shift_remove("use");
        overrides.shift_remove("settings");
        Instance {
            metadata: None,
            definition: self.layout.definition_id(id).into(),
            settings,
            origins,
            overrides,
        }
    }
}

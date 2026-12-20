use super::*;

pub use settings::Origin;

pub struct Instance {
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
        render_error(&self.cause, path, legacy)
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

    pub fn site(&self) -> Option<&Site> {
        self.cause
            .downcast_ref::<crate::config::Diagnostic>()
            .map(|diagnostic| &diagnostic.site)
    }
}

impl std::fmt::Display for LayoutError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{:#}", self.cause)
    }
}

// The catalogue's JSON error remains a single string.
impl Serialize for LayoutError {
    fn serialize<S: serde::Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.collect_str(self)
    }
}

#[derive(Default)]
pub struct Inspection {
    pub profile: Option<String>,
    pub islands: usize,
    pub buttons: usize,
    pub activities: usize,
    pub references: Vec<Reference>,
    pub instances: BTreeMap<String, Instance>,
    pub(crate) declarations: BTreeMap<String, Object>,
    pub errors: Vec<LayoutError>,
}

impl Inspection {
    pub(crate) fn record(&mut self, failure: Failure, cause: impl Into<anyhow::Error>) {
        self.errors.push(LayoutError {
            failure,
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
            Some(problem) => Err(problem.cause),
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

    // Human checks can probe saved aliases without loading their providers or
    // adding dormant definitions to the running shell's watch list.
    pub fn missing_unplaced(
        &self,
        layout: &Path,
        defaults: &Path,
    ) -> Vec<(&Reference, Option<String>)> {
        let roots = Library::roots(layout, defaults);
        let mut names = None;
        let mut warnings = Vec::new();
        let missing = self.missing_definitions();
        for alias in &self.references {
            if !matches!(alias.kind, ReferenceKind::DefinitionUse)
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
    Ok(catalog.analyze(&mut files).inspection)
}

impl Catalog {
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

    pub(super) fn instance(
        &self,
        widget: &Widget,
        definition: String,
        origins: BTreeMap<String, Origin>,
    ) -> Instance {
        let mut overrides = self
            .layout
            .overrides
            .value()
            .get(&widget.id)
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        overrides.shift_remove("use");
        overrides.shift_remove("settings");
        let settings = widget
            .settings
            .get("settings")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        Instance {
            definition,
            settings,
            origins,
            overrides,
        }
    }
}

pub struct Manifest {
    pub id: String,
    pub path: PathBuf,
    pub fields: Object,
}

impl Manifest {
    pub fn read(input: &Path) -> Result<Self> {
        let (id, file) = DefinitionFile::standalone(input, &mut Files::new())?;
        Self::load(id, file)
    }

    pub fn find(layout: &Path, defaults: &Path, id: &str) -> Result<Option<Self>> {
        let dirs = [layout.with_file_name("widgets"), defaults.join("widgets")];
        match DefinitionFile::find(&dirs, id, &mut Files::new()) {
            Ok(file) => Self::load(id.to_owned(), file).map(Some),
            Err(e) if e.is::<package::MissingDefinition>() => Ok(None),
            Err(e) => Err(e),
        }
    }

    fn load(id: String, file: DefinitionFile) -> Result<Self> {
        let doc = read(&file.path)?;
        DEFINITION.check(&doc, &id)?;
        Ok(Self {
            id,
            path: file.path,
            fields: doc.into_value(),
        })
    }

    pub fn kind(&self) -> &str {
        if let Some(activity) = self.fields.get("activity") {
            if activity.get("qml").is_some() {
                "QML activity"
            } else {
                "Command activity"
            }
        } else if self
            .fields
            .get("popup")
            .is_some_and(|v| v.get("qml").is_some())
        {
            "QML popup"
        } else {
            self.fields
                .get("source")
                .and_then(Value::as_str)
                .unwrap_or("Command")
        }
    }
}

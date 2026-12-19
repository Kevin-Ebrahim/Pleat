use super::*;

pub use settings::Origin;

pub struct Instance {
    pub definition: String,
    pub settings: Object,
    pub overrides: Object,
    pub origins: BTreeMap<String, Origin>,
}

pub enum ReferenceKind {
    Button { position: String },
    Activity { side: Option<String> },
    Feedback,
    DefinitionUse,
    Popup { from: String, gesture: String },
}

pub struct Reference {
    pub instance: String,
    pub definition: String,
    pub kind: ReferenceKind,
    pub site: Site,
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

impl LayoutError {
    pub fn missing_definition(&self) -> Option<&str> {
        self.cause
            .downcast_ref::<package::MissingDefinition>()
            .map(|missing| missing.0.as_str())
    }

    pub fn rejected_setting(&self) -> Option<&settings::RejectedSetting> {
        self.cause.downcast_ref()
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

#[derive(Default)]
pub struct Inspection {
    pub profile: Option<String>,
    pub islands: usize,
    pub buttons: usize,
    pub activities: usize,
    pub references: Vec<Reference>,
    pub instances: BTreeMap<String, Instance>,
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
            if matches!(r.kind, ReferenceKind::DefinitionUse) || !seen.insert(&r.instance) {
                return None;
            }
            Some((r.instance.as_str(), self.instances.get(&r.instance)?))
        })
    }

    pub fn placements_of(&self, id: &str) -> impl Iterator<Item = &Reference> {
        self.references
            .iter()
            .filter(move |r| r.instance == id && !matches!(r.kind, ReferenceKind::DefinitionUse))
    }

    pub fn references_to(&self, definition: &str) -> impl Iterator<Item = &Reference> {
        self.references
            .iter()
            .filter(move |r| r.definition == definition)
    }

    // Human checks can probe saved aliases without loading their providers or
    // adding dormant definitions to the running shell's watch list.
    pub fn missing_unplaced(&self, layout: &Path, defaults: &Path) -> Vec<(&Reference, String)> {
        let roots = Library::roots(layout, defaults);
        let mut names = None;
        let mut warnings = Vec::new();
        let missing = self.missing_definitions();
        for alias in &self.references {
            if !matches!(alias.kind, ReferenceKind::DefinitionUse)
                || self.placements_of(&alias.instance).next().is_some()
                || missing.contains(alias.definition.as_str())
            {
                continue;
            }
            if let Err(error) = DefinitionFile::find(&roots, &alias.definition, &mut Files::new())
                && error.is::<package::MissingDefinition>()
            {
                let available = names.get_or_insert_with(|| DefinitionFile::discover(&roots));
                let hint = crate::config::suggestion(
                    &alias.definition,
                    available.iter().map(String::as_str),
                );
                warnings.push((alias, hint));
            }
        }
        warnings
    }
}

// Detail views can still inspect valid instances when another provider failed.
pub fn inspect(path: &Path, defaults: &Path, profile: Option<&str>) -> Result<Inspection> {
    let mut files = Files::new();
    let catalog = Catalog::open(path, defaults, &mut files, profile)?;
    Ok(catalog.analyze(&mut files).inspection)
}

impl Catalog {
    pub(super) fn layout_references(&self) -> Inspection {
        let layout = &self.layout;
        let mut report = Inspection {
            profile: layout.profile.clone(),
            islands: layout.explicit_islands,
            buttons: layout.placements.len(),
            activities: layout.activities.len(),
            ..Default::default()
        };
        let mut record = |id: &str, kind: ReferenceKind, site: &Site| {
            if id.starts_with("bar.") {
                return;
            }
            report.references.push(Reference {
                instance: id.into(),
                definition: self.definition_id(id).into(),
                kind,
                site: site.clone(),
            });
        };
        for group in &layout.islands {
            let position = group["position"].as_str().unwrap_or("right");
            for id in group["widgets"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(Value::as_str)
            {
                if let Some(site) = layout.placements.get(id) {
                    record(
                        id,
                        ReferenceKind::Button {
                            position: position.into(),
                        },
                        site,
                    );
                }
            }
            let activities = &group["dynamic"]["activities"];
            for (list, side) in [
                (activities, None),
                (&activities["left"], Some("left")),
                (&activities["right"], Some("right")),
            ] {
                for id in list
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(Value::as_str)
                {
                    record(
                        id,
                        ReferenceKind::Activity {
                            side: side.map(str::to_owned),
                        },
                        &layout.activities[id],
                    );
                }
            }
        }
        for (id, site) in &layout.feedback {
            record(id, ReferenceKind::Feedback, site);
        }
        for (id, value) in layout.overrides.value() {
            if value.get("use").is_some() {
                let site = layout
                    .overrides
                    .root()
                    .child(id)
                    .child("use")
                    .at(format!("widgets.{id}.use"))
                    .site();
                record(id, ReferenceKind::DefinitionUse, &site);
            }
        }
        report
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
                        definition: self.definition_id(id).into(),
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

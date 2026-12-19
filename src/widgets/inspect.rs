use super::*;

pub enum Origin {
    Default,
    Reset(Site),
    Override(Site),
}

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

#[derive(Default)]
pub struct Inspection {
    pub profile: Option<String>,
    pub islands: usize,
    pub buttons: usize,
    pub activities: usize,
    pub references: Vec<Reference>,
    pub instances: BTreeMap<String, Instance>,
    pub missing: BTreeSet<String>,
    pub errors: BTreeMap<String, String>,
}

impl Inspection {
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
        for alias in &self.references {
            if !matches!(alias.kind, ReferenceKind::DefinitionUse)
                || self.placements_of(&alias.instance).next().is_some()
                || self.missing.contains(&alias.definition)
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
    fn origin(&self, id: &str, key: &str) -> Origin {
        let overrides = &self.layout.overrides;
        let path = ["widgets", id, "settings", key];
        if overrides
            .value()
            .get(id)
            .is_some_and(|v| v["settings"].get(key).is_some())
        {
            return Origin::Override(
                overrides
                    .root()
                    .child(id)
                    .child("settings")
                    .child(key)
                    .at(path.join("."))
                    .site(),
            );
        }
        for (prefix, removed, site) in self.layout.resets.iter().rev() {
            if prefix.len() <= path.len()
                && prefix.iter().zip(path).all(|(a, b)| a == b)
                && path[prefix.len()..]
                    .iter()
                    .try_fold(removed, |v, field| v.get(*field))
                    .is_some()
            {
                return Origin::Reset(site.clone());
            }
        }
        Origin::Default
    }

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

    pub(super) fn popup_targets(
        &self,
        from: &str,
        settings: &Object,
        origin: &Field,
    ) -> Vec<Reference> {
        let mut targets = Vec::new();
        if let Some(bindings) = settings.get("interactions").and_then(Value::as_object) {
            for (gesture, binding) in bindings {
                if let Some(id) = binding.as_str().and_then(|s| s.strip_prefix("popup:")) {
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

    pub(super) fn instance(&self, found: &Resolved) -> Instance {
        let id = &found.widget.id;
        let layout = &self.layout;
        let origins = found
            .setting_definitions
            .keys()
            .map(|key| (key.clone(), self.origin(id, key)))
            .collect();
        let mut overrides = layout
            .overrides
            .value()
            .get(id)
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        overrides.shift_remove("use");
        overrides.shift_remove("settings");
        let settings = found
            .widget
            .settings
            .get("settings")
            .and_then(Value::as_object)
            .cloned()
            .unwrap_or_default();
        Instance {
            definition: found.definition_id.clone(),
            settings,
            origins,
            overrides,
        }
    }
}

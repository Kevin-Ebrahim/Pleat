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

pub struct Reference {
    pub instance: String,
    pub definition: String,
    pub placement: String,
    pub active: bool,
    pub(super) popup_from: Option<String>,
    pub site: Site,
}

#[derive(Default)]
pub struct Inspection {
    pub profile: Option<String>,
    pub(super) replaced_clock: bool,
    pub islands: usize,
    pub buttons: usize,
    pub activities: usize,
    pub references: Vec<Reference>,
    pub instances: BTreeMap<String, Instance>,
    pub missing: BTreeSet<String>,
    pub errors: BTreeMap<String, String>,
}

impl Inspection {
    pub fn placements(&self, id: &str) -> String {
        self.references
            .iter()
            .filter(|r| r.active && r.instance == id)
            .map(|r| r.placement.as_str())
            .collect::<Vec<_>>()
            .join(", ")
    }
}

pub fn inspect(path: &Path, defaults: &Path, profile: Option<&str>) -> Result<Inspection> {
    let mut files = Files::new();
    let catalog = Catalog::open(path, defaults, &mut files, profile)?;
    let mut report = Inspection::default();
    // Keep the partial result so lookup can still describe a valid neighbour.
    let _ = catalog.dependencies(&BTreeSet::new(), &mut files, &mut report);
    Ok(report)
}

impl Catalog {
    // A package can be referenced by a dormant instance or by a shortcut
    // outside the active bar. Their errors do not invalidate the layout.
    pub(super) fn dependencies(
        &self,
        extra: &BTreeSet<String>,
        files: &mut Files,
        report: &mut Inspection,
    ) -> Result<()> {
        let active = self.active(files, report);
        let overrides = self.layout.overrides.value();
        for (id, value) in overrides {
            let root = self
                .layout
                .overrides
                .root()
                .child(id)
                .at(format!("widgets.{id}"));
            let definition = self.definition_id(id);
            let (site, placement) = if value.get("use").is_some() {
                (root.child("use").site(), format!("uses {definition}"))
            } else if !report
                .references
                .iter()
                .any(|r| r.active && r.instance == *id)
            {
                (root.site(), "unplaced".into())
            } else {
                continue;
            };
            report.references.push(Reference {
                instance: id.clone(),
                definition: definition.into(),
                placement,
                site,
                active: false,
                popup_from: None,
            });
        }
        let mut invalid = None;
        for id in overrides.keys().chain(extra) {
            if report.instances.contains_key(id) || report.errors.contains_key(id) {
                continue;
            }
            match self.resolve_recording(id, files, Some(report)) {
                Ok(found) => {
                    report.instances.insert(id.clone(), self.instance(&found));
                }
                Err(error) => {
                    report.errors.insert(id.clone(), format!("{error:#}"));
                    if error.is::<package::MissingDefinition>() {
                        report.missing.insert(self.definition_id(id).into());
                    }
                    if matches!(&self.library, Library::Directories { change: Some((changed, _)), .. }
                        if self.definition_id(id) == changed)
                    {
                        invalid.get_or_insert(error);
                    }
                }
            }
        }
        active?;
        if let Some(error) = invalid {
            return Err(error);
        }
        Ok(())
    }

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

    pub(super) fn placements(&self) -> Inspection {
        let layout = &self.layout;
        let mut report = Inspection {
            profile: layout.profile.clone(),
            islands: layout.explicit_islands,
            buttons: layout.placements.len(),
            activities: layout.activities.len(),
            ..Default::default()
        };
        let mut record = |id: &str, placement: String, site: &Site| {
            if id.starts_with("bar.") {
                return;
            }
            report.references.push(Reference {
                instance: id.into(),
                definition: self.definition_id(id).into(),
                placement,
                active: true,
                popup_from: None,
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
                    record(id, format!("{position} island"), site);
                }
            }
            let activities = &group["dynamic"]["activities"];
            for (list, place) in [
                (activities, "dynamic island"),
                (&activities["left"], "left of clock"),
                (&activities["right"], "right of clock"),
            ] {
                for id in list
                    .as_array()
                    .into_iter()
                    .flatten()
                    .filter_map(Value::as_str)
                {
                    record(id, place.into(), &layout.activities[id]);
                }
            }
        }
        for (id, site) in &layout.feedback {
            record(id, "feedback".into(), site);
        }
        report
    }

    pub(super) fn shortcuts(&self, report: &mut Inspection, id: &str, targets: &[(String, Site)]) {
        let active = id == "bar.clock" || self.layout.placements.contains_key(id);
        for (target, site) in targets {
            report.references.push(Reference {
                definition: self.definition_id(target).into(),
                placement: shortcut(id, site),
                active,
                popup_from: Some(id.into()),
                instance: target.clone(),
                site: site.clone(),
            });
        }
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

fn shortcut(id: &str, site: &Site) -> String {
    format!(
        "{id}.{} opens popup",
        site.path.rsplit('.').next().unwrap_or("interaction")
    )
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

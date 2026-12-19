use super::*;
use std::collections::VecDeque;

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
    pub fn placements(&self, id: &str) -> String {
        self.references
            .iter()
            .filter(|r| r.instance == id && !r.placement.starts_with("uses "))
            .map(|r| r.placement.as_str())
            .collect::<Vec<_>>()
            .join(", ")
    }
}

pub fn inspect(path: &Path, defaults: &Path, profile: Option<&str>) -> Result<Inspection> {
    Ok(Catalog::open(path, defaults, &mut Files::new(), profile)?.inspect(&BTreeSet::new()))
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
        for (prefix, site) in self.layout.resets.iter().rev() {
            if prefix.len() <= path.len() && prefix.iter().zip(path).all(|(a, b)| a == b) {
                return Origin::Reset(site.clone());
            }
        }
        Origin::Default
    }

    // Keep each incoming edge, even if its target is missing or was visited
    // through another gesture. Only resolving a provider is deduplicated.
    pub(super) fn inspect(&self, extra: &BTreeSet<String>) -> Inspection {
        let layout = &self.layout;
        let mut report = Inspection {
            profile: layout.profile.clone(),
            islands: layout.explicit_islands,
            buttons: layout.placements.len(),
            activities: layout.activities.len(),
            ..Default::default()
        };
        let mut pending = VecDeque::new();
        let mut record = |id: &str, placement: String, site: &Site| {
            if id.starts_with("bar.") {
                return;
            }
            report.references.push(Reference {
                instance: id.into(),
                definition: self.definition_id(id).into(),
                placement,
                site: site.clone(),
            });
            pending.push_back(id.to_owned());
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
        for (id, value) in layout.overrides.value() {
            let root = layout
                .overrides
                .root()
                .child(id)
                .at(format!("widgets.{id}"));
            if value.get("use").is_some() {
                record(
                    id,
                    format!("uses {}", self.definition_id(id)),
                    &root.child("use").site(),
                );
            } else if !layout.placements.contains_key(id) && !layout.activities.contains_key(id) {
                record(id, "unplaced".into(), &root.site());
            }
        }
        let clock = layout.clock.root().at("bar.clock");
        if let Some(settings) = layout.styles.bar["clock"].as_object()
            && settings.get("visible") != Some(&Value::Bool(false))
        {
            for (id, site) in popup_targets(settings, &clock) {
                record(&id, shortcut("bar.clock", &site), &site);
            }
        }
        pending.extend(extra.iter().cloned());
        let mut visited = BTreeSet::new();
        while let Some(id) = pending.pop_front() {
            if !visited.insert(id.clone()) {
                continue;
            }
            let found = match self.resolve(&id, &mut Files::new()) {
                Ok(found) => found,
                Err(e) => {
                    if e.is::<package::MissingDefinition>() {
                        report.missing.insert(self.definition_id(&id).to_owned());
                    }
                    report.errors.insert(id, format!("{e:#}"));
                    continue;
                }
            };
            for (target, site) in found.targets {
                report.references.push(Reference {
                    definition: self.definition_id(&target).into(),
                    placement: shortcut(&id, &site),
                    instance: target.clone(),
                    site,
                });
                pending.push_back(target);
            }
            let origins = found
                .setting_definitions
                .keys()
                .map(|key| (key.clone(), self.origin(&id, key)))
                .collect();
            let mut overrides = layout
                .overrides
                .value()
                .get(&id)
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
            report.instances.insert(
                id,
                Instance {
                    definition: found.definition_id,
                    settings,
                    origins,
                    overrides,
                },
            );
        }
        report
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

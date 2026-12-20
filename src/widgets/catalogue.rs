use super::*;

pub fn entries(path: &Path, fallback: &Path, profile: Option<&str>) -> Result<Vec<Entry>> {
    Ok(Catalog::open(path, fallback, &mut Files::new(), profile, &mut None)?.describe())
}

// The script-facing catalogue preserves its original row order and omits
// successful shadowed definitions. Human views can show both identities.
struct Inventory {
    remaining: BTreeSet<String>,
    shadowed: Vec<String>,
}

impl Catalog {
    fn inventory(&self) -> Inventory {
        let mut remaining = self.definition_names();
        let mut shadowed = Vec::new();
        for r in &self.layout.references {
            if matches!(r.kind, ReferenceKind::DefinitionUse) {
                if r.definition != r.instance && remaining.contains(&r.instance) {
                    shadowed.push(r.instance.clone());
                }
                remaining.insert(r.instance.clone());
            }
        }
        remaining.extend(self.layout.activities().map(|r| r.instance.clone()));
        for id in self.layout.buttons() {
            remaining.remove(id);
        }
        Inventory {
            remaining,
            shadowed,
        }
    }

    fn describe(&self) -> Vec<Entry> {
        let Inventory {
            remaining,
            shadowed,
        } = self.inventory();
        let activities: BTreeSet<_> = self.layout.activities().map(|r| &r.instance).collect();
        let mut entries: Vec<_> = self
            .layout
            .buttons()
            .map(|id| (id, true))
            .chain(remaining.iter().map(|id| (id, false)))
            .map(|(id, placed)| Entry {
                id: id.clone(),
                placed,
                activity: activities.contains(id),
                definition: Definition::from_result(
                    id,
                    self.resolve(id, &mut Files::new()).provider,
                ),
            })
            .collect();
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

    // Only lookup needs dormant values. Neither their shortcuts nor their
    // watches are part of the running layout.
    fn inspect_saved(&self, id: &str, report: &mut Inspection) {
        if Layout::is_bar_element(id) || report.requires_provider(id) {
            return;
        }
        self.saved_reference(id, report);
        self.provider(id, self.resolve(id, &mut Files::new()), report);
    }

    pub(super) fn saved_reference(&self, id: &str, report: &mut Inspection) {
        let overrides = &self.layout.overrides;
        if overrides.value()[id].get("use").is_none() {
            report.references.push(Reference {
                instance: id.into(),
                definition: id.into(),
                kind: ReferenceKind::Override,
                site: overrides
                    .root()
                    .child(id)
                    .at(format!("widgets.{id}"))
                    .site(),
            });
        }
    }
}

pub struct Listing {
    pub inspection: Inspection,
    pub available: BTreeMap<String, Definition>,
    pub failed: bool,
}

pub fn catalogue(path: &Path, defaults: &Path, profile: Option<&str>) -> Result<Listing> {
    let mut files = Files::new();
    let catalog = Catalog::open(path, defaults, &mut files, profile, &mut None)?;
    let mut inspection = catalog.inspect(&mut files);
    let Inventory {
        remaining,
        shadowed,
    } = catalog.inventory();
    let mut available = BTreeMap::new();
    // Only invalid catalogue entries affect the exit code. Layout errors
    // such as an unsupported role still appear in the inspection.
    let mut failed = false;
    for id in catalog.layout.buttons().chain(&remaining) {
        if !Layout::is_bar_element(id)
            && (inspection.requires_provider(id)
                || catalog.layout.overrides.value().contains_key(id))
        {
            catalog.inspect_saved(id, &mut inspection);
            failed |= !inspection.instances.contains_key(id);
        } else {
            let result = catalog.resolve(id, &mut files).provider;
            available.insert(id.clone(), Definition::from_result(id, result));
        }
    }
    // Direct overrides can outlive their definition files. Show them without
    // changing the script-facing inventory or its exit status.
    for id in catalog.layout.overrides.value().keys() {
        if !remaining.contains(id) {
            catalog.inspect_saved(id, &mut inspection);
        }
    }
    for id in shadowed {
        let definition = Definition::from_result(&id, catalog.definition(&id));
        available.insert(id, definition);
    }
    failed |= available
        .values()
        .any(|d| matches!(d, Definition::Invalid { .. }));
    Ok(Listing {
        inspection,
        available,
        failed,
    })
}

pub struct DefinitionInfo {
    pub path: PathBuf,
    pub metadata: Option<Object>,
    pub setting_definitions: Object,
    pub kind: &'static str,
    pub activity: bool,
}

impl DefinitionInfo {
    pub fn read(input: &Path) -> Result<Self> {
        let (id, file) = DefinitionFile::standalone(input, &mut Files::new())?;
        let doc = read(&file.path)?;
        Ok(Self::from_checked(&CheckedDefinition::check(
            &id,
            (file, doc),
        )?))
    }

    fn from_checked(definition: &CheckedDefinition) -> Self {
        let fields = definition.doc.value();
        let mapping = |key: &str| fields.get(key).and_then(Value::as_object).cloned();
        Self {
            path: definition.file.path.clone(),
            metadata: mapping("metadata"),
            setting_definitions: mapping("settings").unwrap_or_default(),
            kind: Self::kind(fields),
            activity: fields.contains_key("activity"),
        }
    }

    fn kind(fields: &Object) -> &'static str {
        let source = Source::from_definition(fields);
        let activity = fields.get("activity");
        let popup = fields.get("popup").is_some_and(|p| p.get("qml").is_some());
        match (activity, popup) {
            (Some(a), true) if a.get("qml").is_some() => "QML activity and popup",
            (Some(a), false) if a.get("qml").is_some() => "QML activity",
            (Some(_), true) => "Command activity and QML popup",
            (Some(_), false) => "Command activity",
            (None, true) => "QML popup",
            (None, false) if source == Some(Source::Command) => "Command",
            _ => source.map_or("Unknown", Source::name),
        }
    }
}

// An instance and a definition can share a name without referring to each other.
pub struct Lookup {
    id: String,
    pub inspection: Inspection,
    pub instance: Option<String>,
    pub builtin: bool,
    pub definition: Option<DefinitionInfo>,
    pub warning: Option<LayoutError>,
    pub default_error: Option<LayoutError>,
}

impl Lookup {
    pub fn errors(&self) -> impl Iterator<Item = &LayoutError> {
        self.inspection.errors.iter().filter(|error| {
            error.missing_definition() == Some(self.id.as_str())
                || self.inspection.affects(error, &self.id)
        })
    }

    pub fn failed(&self) -> bool {
        self.default_error.is_some() || self.errors().next().is_some()
    }
}

pub fn lookup(path: &Path, defaults: &Path, profile: Option<&str>, id: &str) -> Result<Lookup> {
    let mut files = Files::new();
    let catalog = Catalog::open(path, defaults, &mut files, profile, &mut None)?;
    let mut inspection = catalog.layout_references();
    catalog.providers(&mut files, &mut inspection, View::Lookup(id));
    for name in catalog.layout.overrides.value().keys() {
        if name == id || catalog.layout.definition_id(name) == id {
            catalog.inspect_saved(name, &mut inspection);
        }
    }
    let instance = inspection.instance_names().get(id).map(|s| s.to_string());
    let referenced = inspection.references_to(id).next().is_some();
    let builtin = Layout::is_bar_element(id);
    let discovered = !builtin && catalog.definition_names().contains(id);
    ensure!(
        builtin || instance.is_some() || referenced || discovered,
        "Unknown widget '{id}'. See `pleat widgets`."
    );

    let mut detail = Lookup {
        id: id.into(),
        inspection,
        instance,
        builtin,
        definition: None,
        warning: None,
        default_error: None,
    };
    // Prefer located use errors over a second, unlocated missing-file error.
    if builtin
        || (!referenced && !discovered)
        || detail.inspection.missing_definitions().contains(id)
    {
        return Ok(detail);
    }
    let same_instance = detail.instance.as_deref() == Some(id);
    let defaults = match catalog.checked_definition(id, &mut files) {
        // Overrides cannot repair a file or schema error. The provider already
        // reported it with the instance's own context.
        Err(_) if same_instance => return Ok(detail),
        Err(error) => Err(error),
        Ok(checked) => {
            detail.definition = Some(DefinitionInfo::from_checked(&checked));
            let overrides = catalog
                .layout
                .overrides
                .value()
                .get(id)
                .and_then(Value::as_object);
            if same_instance && overrides.is_none_or(|o| o.keys().all(|k| k == "use")) {
                return Ok(detail);
            }
            catalog.build(
                id,
                id,
                checked,
                catalog.layout.overrides.empty(),
                &mut files,
                &mut settings::Values::default(),
            )
        }
    };
    if let Err(cause) = defaults {
        let error = LayoutError {
            context: None,
            failure: Failure::Provider(id.into()),
            cause,
        };
        if same_instance && detail.inspection.instances.contains_key(id) {
            detail.warning = Some(error);
        } else if !same_instance
            || !detail.errors().any(|e| {
                matches!(&e.failure, Failure::Provider(name) if name == id) && e.same_cause(&error)
            })
        {
            detail.default_error = Some(error);
        }
    }
    Ok(detail)
}

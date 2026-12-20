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
        self.provider(id, self.resolve(id, &mut Files::new()), report, None);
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

// A name can identify both an instance and an independent definition.
// Check the latter without applying the instance's overrides.
pub fn lookup(
    path: &Path,
    defaults: &Path,
    profile: Option<&str>,
    id: &str,
) -> Result<(Inspection, Option<Definition>)> {
    let mut files = Files::new();
    let catalog = Catalog::open(path, defaults, &mut files, profile, &mut None)?;
    let mut report = catalog.inspect(&mut files);
    for name in catalog.layout.overrides.value().keys() {
        if name == id || catalog.layout.definition_id(name) == id {
            catalog.inspect_saved(name, &mut report);
        }
    }
    // Discovery includes broken symlinks, while a plain alias need not
    // have any file of its own. Only validate the requested definition.
    let definition = catalog
        .definition_names()
        .contains(id)
        .then(|| Definition::from_result(id, catalog.definition(id)));
    Ok((report, definition))
}

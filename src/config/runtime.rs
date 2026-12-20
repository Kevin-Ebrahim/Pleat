use super::{Configuration, Outcome, RejectedSetting, Snapshot};
use crate::widgets::{LayoutError, ReferenceKind};
use serde::Serialize;
use std::collections::BTreeMap;

// The shell keeps this index alongside the accepted snapshot. A provider slot
// points into that snapshot only. Its index is never part of widget identity.
#[derive(Serialize)]
struct Instance<'a> {
    definition: &'a str,
    provider: (&'static str, usize),
    placements: Vec<Placement<'a>>,
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    numbers: BTreeMap<&'a str, String>,
}

#[derive(Serialize)]
struct Placement<'a> {
    #[serde(flatten)]
    kind: &'a ReferenceKind,
    order: usize,
}

#[derive(Serialize)]
struct RuntimeReport<'a> {
    #[serde(flatten)]
    snapshot: &'a Snapshot<'a>,
    #[serde(skip_serializing_if = "Option::is_none")]
    instances: Option<BTreeMap<&'a str, Instance<'a>>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    rejected: Option<&'a RejectedSetting>,
    #[serde(skip_serializing_if = "BTreeMap::is_empty")]
    declarations: BTreeMap<&'a str, BTreeMap<&'a str, String>>,
    #[serde(skip_serializing_if = "Option::is_none")]
    diagnostic: Option<String>,
}

impl Snapshot<'_> {
    pub fn runtime_report(
        &self,
        render: impl FnOnce(&LayoutError) -> String,
    ) -> impl Serialize + '_ {
        let (instances, declarations) = match &self.outcome {
            Outcome::Config(config) => (Some(self.index(config)), self.declarations()),
            Outcome::Error(_) => (None, BTreeMap::new()),
        };
        RuntimeReport {
            snapshot: self,
            instances,
            declarations,
            rejected: self.rejected.as_ref(),
            diagnostic: self.inspection.errors.first().map(render),
        }
    }

    // A fragment may fail before its definition loads. Keep the accepted
    // constraints once per definition, outside the comparison index.
    fn declarations(&self) -> BTreeMap<&str, BTreeMap<&str, String>> {
        let mut declarations = BTreeMap::new();
        for (id, specs) in &self.inspection.declarations {
            let mut settings = BTreeMap::new();
            for (key, spec) in specs {
                let fields = ["type", "min", "max", "step", "options"]
                    .into_iter()
                    .filter_map(|field| spec.get(field).map(|v| (field.to_owned(), v.clone())))
                    .collect();
                settings.insert(key.as_str(), serde_json::Value::Object(fields).to_string());
            }
            declarations.insert(id.as_str(), settings);
        }
        declarations
    }

    fn index<'a>(&'a self, config: &'a Configuration) -> BTreeMap<&'a str, Instance<'a>> {
        let mut instances = BTreeMap::new();
        for (group, providers) in [
            ("widgets", &config.widgets),
            ("auxiliary", &config.auxiliary),
        ] {
            for (index, provider) in providers.iter().enumerate() {
                let id = provider.id.as_str();
                let instance = self.inspection.instances.get(id);
                let definition = instance.map_or(id, |i| i.definition.as_str());
                let numbers = instance
                    .into_iter()
                    .flat_map(|i| &i.settings)
                    .filter(|(_, value)| value.is_number())
                    .map(|(key, value)| (key.as_str(), value.to_string()))
                    .collect();
                instances.insert(
                    id,
                    Instance {
                        definition,
                        numbers,
                        provider: (group, index),
                        placements: Vec::new(),
                    },
                );
            }
        }
        // Use the final island list, including implicit elements and clock
        // replacement. Only islands on the same side affect one another's order.
        let mut counts = BTreeMap::new();
        let mut orders = BTreeMap::new();
        for island in &config.islands {
            let next = counts
                .entry(island["position"].as_str().unwrap())
                .or_insert(0);
            orders.insert(island["id"].as_str().unwrap(), *next);
            *next += 1;
        }
        for reference in &self.inspection.references {
            if let Some(island) = reference.kind.placement_island()
                && let Some(instance) = instances.get_mut(reference.instance.as_str())
            {
                instance.placements.push(Placement {
                    kind: &reference.kind,
                    order: orders[island],
                });
            }
        }
        // A shared provider has at most one activity and one button. Compare
        // them in role order even if the islands trade places in the file.
        for instance in instances.values_mut() {
            instance
                .placements
                .sort_by_key(|p| matches!(p.kind, ReferenceKind::Button { .. }));
        }
        instances
    }
}

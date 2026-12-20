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
    #[serde(skip_serializing_if = "Option::is_none")]
    diagnostic: Option<String>,
}

impl Snapshot<'_> {
    pub fn runtime_report(
        &self,
        render: impl FnOnce(&LayoutError) -> String,
    ) -> impl Serialize + '_ {
        RuntimeReport {
            snapshot: self,
            instances: match &self.outcome {
                Outcome::Config(config) => Some(self.index(config)),
                Outcome::Error(_) => None,
            },
            rejected: self.rejected.as_ref(),
            diagnostic: self.inspection.errors.first().map(render),
        }
    }

    fn index<'a>(&'a self, config: &'a Configuration) -> BTreeMap<&'a str, Instance<'a>> {
        let mut instances = BTreeMap::new();
        for (group, providers) in [
            ("widgets", &config.widgets),
            ("auxiliary", &config.auxiliary),
        ] {
            for (index, provider) in providers.iter().enumerate() {
                let id = provider.id.as_str();
                let definition = self
                    .inspection
                    .instances
                    .get(id)
                    .map_or(id, |i| i.definition.as_str());
                instances.insert(
                    id,
                    Instance {
                        definition,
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

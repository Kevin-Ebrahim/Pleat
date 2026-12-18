use super::*;
use crate::{Object as Map, config::Location};
use anyhow::{Result, bail, ensure};
use serde_json::Value;

#[derive(Clone, Copy, PartialEq)]
enum Stage {
    Fragment,
    Complete,
}

impl Section {
    pub(crate) fn check(self, fields: &Map, lines: Location<'_>, path: &str) -> Result<()> {
        self.validate(fields, lines, path, Stage::Complete)
    }

    pub(in crate::config) fn fragment(self, doc: &crate::config::Document) -> Result<()> {
        self.validate(doc.value(), doc.root(), "", Stage::Fragment)
    }

    fn validate(self, fields: &Map, lines: Location<'_>, path: &str, stage: Stage) -> Result<()> {
        for (key, value) in fields {
            let child = lines.child(key);
            let Some((_, kind)) = self.fields().find(|(k, _)| k == key) else {
                if path.is_empty() {
                    bail!("{child}: unknown option '{key}'");
                }
                bail!("{child}: {path}: unknown option '{key}'");
            };
            let at = if path.is_empty() {
                key.clone()
            } else {
                format!("{path}.{key}")
            };
            let location = || format!("{child}: {at}");
            match kind {
                Flag => ensure!(value.is_boolean(), "{} must be true or false", location()),
                Text => ensure!(value.is_string(), "{} must be text", location()),
                Integer(low, high) | Number(low, high) => {
                    if key == "step" {
                        ensure!(
                            value.as_i64().is_some_and(|n| n > 0),
                            "{} needs a positive step",
                            location()
                        );
                    }
                    ensure!(
                        (matches!(kind, Number(..)) || value.is_i64())
                            && value
                                .as_f64()
                                .is_some_and(|n| (low as f64..=high as f64).contains(&n)),
                        "{} must be {low}–{high}",
                        location()
                    );
                }
                Positive => ensure!(
                    value.as_f64().is_some_and(|v| v > 0.0),
                    "{} must be a positive number",
                    location()
                ),
                Choices(names) => ensure!(
                    value.as_str().is_some_and(|v| names.contains(&v)),
                    "{} must be {}",
                    location(),
                    names.join(", ")
                ),
                Object(section) => {
                    let Some(obj) = value.as_object() else {
                        bail!("{} must be a mapping", location())
                    };
                    section.validate(obj, child, &at, stage)?;
                }
                Named(section) => {
                    let Some(map) = value.as_object() else {
                        bail!("{} must be a mapping", location())
                    };
                    for (name, entry) in map {
                        let pos = child.child(name);
                        let Some(obj) = entry.as_object() else {
                            bail!("{pos}: {at}.{name} must be a mapping")
                        };
                        section.validate(obj, pos, &format!("{at}.{name}"), stage)?;
                    }
                }
                List(section) | Islands(section) => {
                    let Some(list) = value.as_array() else {
                        bail!("{} must be a list", location())
                    };
                    for (i, entry) in list.iter().enumerate() {
                        let pos = child.child(&i.to_string());
                        let Some(obj) = entry.as_object() else {
                            bail!("{pos}: {at}[{i}] must be a mapping")
                        };
                        section.validate(obj, pos, &format!("{at}[{i}]"), stage)?;
                    }
                }
                TextMap => ensure!(
                    value
                        .as_object()
                        .is_some_and(|m| m.values().all(Value::is_string)),
                    "{} must map text keys to text values",
                    location()
                ),
                Members(names) if stage == Stage::Complete => names.check(value, &child.at(at))?,
                Activities if stage == Stage::Fragment => {}
                Activities => {
                    let field = child.at(at);
                    if let Some(sides) = value.as_object() {
                        crate::fields(sides, &field.to_string(), &["left", "right"])?;
                        for (side, ids) in sides {
                            SIDE.check(ids, &field.child(side))?;
                        }
                        ensure!(
                            sides
                                .values()
                                .any(|ids| ids.as_array().is_some_and(|ids| !ids.is_empty())),
                            field.error("needs a nonempty list of widget IDs")
                        );
                    } else {
                        ACTIVITIES.check(value, &field)?;
                    }
                }
                Strings | Members(_) => ensure!(
                    value
                        .as_array()
                        .is_some_and(|a| a.iter().all(Value::is_string)),
                    "{} must be a list of strings",
                    location()
                ),
                Command => ensure!(
                    value.as_array().is_some_and(|a| !a.is_empty()
                        && a.iter().all(|v| v
                            .as_str()
                            .is_some_and(|s| !s.is_empty() && !s.contains('\0')))),
                    "{} must be a list of command arguments",
                    location()
                ),
                // Overrides are checked when the widget is resolved. These
                // fields have specialised checks in the corresponding resolver.
                Overrides | Background | Conditions | Source => {}
            }
        }
        if stage == Stage::Complete {
            for &name in self.required {
                ensure!(
                    fields.contains_key(name),
                    lines.at(format!("{path}.{name}")).error("is required")
                );
            }
        }
        Ok(())
    }
}

impl Membership {
    fn check(self, value: &Value, field: &crate::config::Field) -> Result<()> {
        let Some(ids) = value.as_array() else {
            bail!("{field} needs a list of widget IDs")
        };
        ensure!(
            !self.nonempty || !ids.is_empty(),
            field.error("needs a nonempty list of widget IDs")
        );
        let mut seen = std::collections::HashSet::new();
        for (index, id) in ids.iter().enumerate() {
            let Some(name) = id.as_str().filter(|name| !name.trim().is_empty()) else {
                bail!("{field} needs widget IDs")
            };
            ensure!(
                seen.insert(name),
                field
                    .index(index)
                    .error(format!("duplicate {} '{name}'", self.label))
            );
        }
        Ok(())
    }
}

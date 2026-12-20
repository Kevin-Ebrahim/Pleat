use super::*;
use crate::{
    Object as Map,
    config::{Document, Field, Location, document::Node},
    fields, mapping,
};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;

impl Section {
    pub(crate) fn check(self, doc: &Document, path: &str) -> Result<()> {
        self.validate(doc.value(), doc.root(), path, Form::Complete, None)
    }

    pub(in crate::config) fn check_item(self, item: &Node, path: &str) -> Result<()> {
        let fields = item
            .value()
            .as_object()
            .with_context(|| item.root().at(path).error("expected a mapping"))?;
        self.validate(fields, item.root(), path, Form::Complete, None)
    }

    pub(in crate::config) fn fragment(self, doc: &Document, path: &str) -> Result<()> {
        self.validate(doc.value(), doc.root(), path, Form::Fragment, None)
    }

    fn validate(
        self,
        fields: &Map,
        lines: Location<'_>,
        path: &str,
        form: Form,
        entry_name: Option<&str>,
    ) -> Result<()> {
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
                SettingDeclarations => settings::validate(value, &child.at(at), None)?,
                SettingValues => {
                    let instance = entry_name.context("setting overrides require a widget name")?;
                    settings::validate(value, &child.at(at), Some(instance))?
                }
                Flag => ensure!(value.is_boolean(), "{} must be true or false", location()),
                Nonblank => ensure!(
                    value.as_str().is_some_and(|s| !s.trim().is_empty()),
                    "{} needs nonempty text",
                    location()
                ),
                WidgetId => ensure!(
                    value.as_str().is_some_and(crate::valid_widget_id),
                    "{} needs a valid widget ID",
                    location()
                ),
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
                Object(section) | Nonempty(section) => {
                    let Some(obj) = value.as_object() else {
                        bail!("{} must be a mapping", location())
                    };
                    ensure!(
                        !matches!(kind, Nonempty(_)) || !obj.is_empty(),
                        "{} must change a style property",
                        location()
                    );
                    section.validate(obj, child, &at, form, None)?;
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
                        section.validate(obj, pos, &format!("{at}.{name}"), form, Some(name))?;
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
                        // An ordinary list (rules) is replaced whole. Its items
                        // cannot inherit missing fields from another fragment.
                        let item_form = if matches!(kind, List(_)) {
                            Form::Complete
                        } else {
                            form
                        };
                        section.validate(obj, pos, &format!("{at}[{i}]"), item_form, None)?;
                    }
                }
                TextMap => ensure!(
                    value
                        .as_object()
                        .is_some_and(|m| m.values().all(Value::is_string)),
                    "{} must map text keys to text values",
                    location()
                ),
                Members(names) => names.check(value, &child.at(at))?,
                Activities => {
                    let field = child.at(&at);
                    if let Some(sides) = value.as_object() {
                        SIDES.validate(sides, child, &at, form, None)?;
                        ensure!(
                            sides
                                .values()
                                .any(|ids| ids.as_array().is_some_and(|ids| !ids.is_empty())),
                            sides.keys().fold(
                                field.error("needs a nonempty list of widget IDs"),
                                |error, side| { error.related(field.child(side)) }
                            )
                        );
                    } else {
                        ACTIVITIES.check(value, &field)?;
                    }
                }
                Metrics => {
                    let mut seen = std::collections::HashSet::new();
                    ensure!(
                        value.as_array().is_some_and(|keys| !keys.is_empty()
                            && keys.iter().all(|k| k
                                .as_str()
                                .is_some_and(|name| METRICS.contains(&name) && seen.insert(name)))),
                        "{} needs one or more unique metrics from cpu, ram, gpu",
                        location()
                    );
                }
                Strings => ensure!(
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
                Background => ensure!(
                    value.is_string()
                        || value.as_array().is_some_and(
                            |stops| stops.len() == 2 && stops.iter().all(Value::is_string)
                        ),
                    "{} needs a color or two gradient colors",
                    location()
                ),
                Conditions => validate_match(value, &child.at(at))?,
                Source => ensure!(
                    value
                        .as_str()
                        .is_some_and(|name| crate::widgets::sources().contains(&name)),
                    "{}: unknown source",
                    location()
                ),
            }
        }
        for &name in self.required_fields(form) {
            ensure!(
                fields.contains_key(name),
                lines.at(format!("{path}.{name}")).error("is required")
            );
        }
        Ok(())
    }
}

impl Membership {
    pub(in crate::config) fn check_items(self, node: &Node, key: &str) -> Result<()> {
        self.check(node.value(), &node.root().at(key))
    }

    fn check(self, value: &Value, field: &Field) -> Result<()> {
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

fn validate_match(v: &Value, path: &Field) -> Result<()> {
    let conditions = mapping(v, &path.to_string())?;
    ensure!(
        !conditions.is_empty(),
        "{path} must have at least one condition"
    );
    let number = |v: &Value| v.is_f64() || v.as_i64().is_some_and(|x| x.unsigned_abs() < 1 << 53);
    for (name, test) in conditions {
        ensure!(!name.trim().is_empty(), "{path} needs a field name");
        if let Some(ops) = test.as_object() {
            let field = path.child(name);
            fields(ops, &field.to_string(), COMPARISONS)?;
            ensure!(!ops.is_empty(), "{path}.{name} needs a comparison");
            for (op, value) in ops {
                ensure!(number(value), field.child(op).error("needs a number"));
            }
        } else {
            ensure!(
                test.is_string() || test.is_boolean() || number(test),
                "{path}.{name} needs a string, boolean, number or comparison"
            );
        }
    }
    Ok(())
}

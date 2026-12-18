use super::{Document, Location, Scope, theme};
use crate::{Files, Object, fields, mapping, section};
use anyhow::{Context, Result, ensure};
use serde_json::Value;
use std::collections::HashMap;

fn validate_match(v: &Value, path: &str) -> Result<()> {
    let conditions = mapping(v, path)?;
    ensure!(
        !conditions.is_empty(),
        "{path} must have at least one condition"
    );
    let number = |v: &Value| v.is_f64() || v.as_i64().is_some_and(|x| x.unsigned_abs() < 1 << 53);
    for (name, test) in conditions {
        ensure!(!name.trim().is_empty(), "{path} needs a field name");
        if let Some(ops) = test.as_object() {
            fields(ops, &format!("{path}.{name}"), &["lt", "lte", "gt", "gte"])?;
            ensure!(!ops.is_empty(), "{path}.{name} needs a comparison");
            for (op, value) in ops {
                ensure!(number(value), "{path}.{name}.{op} needs a number");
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

pub struct Styles {
    pub theme: Value,
    pub bar: Object,
    surface: Object,
    presets: HashMap<String, Document>,
    defaults: Document,
    groups: HashMap<String, Document>,
}

impl Styles {
    pub fn new(document: &Document, files: &mut Files) -> Result<Self> {
        let data = document.value();
        let lines = document.root();
        let mut styles = Self {
            theme: theme::resolve(
                section(data, "theme", "theme")?,
                lines.child("theme"),
                files,
            )?,
            bar: Object::new(),
            surface: Object::new(),
            presets: HashMap::new(),
            defaults: document.empty(),
            groups: HashMap::new(),
        };
        for (name, settings) in document.section("styles")?.into_fields() {
            ensure!(
                !name.trim().is_empty(),
                "{}: styles needs a nonempty style name",
                settings.root()
            );
            let path = format!("styles.{name}");
            let preset = settings
                .into_mapping()?
                .resolve_fields(|fields, at| styles.resolve(fields, &path, at))?;
            styles.presets.insert(name, preset);
        }
        styles.defaults = styles.layer(document.section("defaults")?, "defaults")?;
        styles.bar = styles.resolve(section(data, "bar", "bar")?, "bar", lines.child("bar"))?;
        styles.surface = styles.bar.clone();
        styles.surface.retain(|k, _| {
            matches!(
                k.as_str(),
                "background" | "radius" | "border_color" | "border_width"
            )
        });
        for key in ["clock", "workspaces"] {
            let mut skin = styles.surface.clone();
            skin.extend(section(&styles.bar, key, key)?.clone());
            styles.bar.insert(key.into(), skin.into());
        }
        Ok(styles)
    }

    fn color(&self, v: &Value, path: &str) -> Result<Value> {
        if theme::hex(v, true) {
            return Ok(v.clone());
        }
        let name = v
            .as_str()
            .with_context(|| format!("{path} needs a color"))?;
        self.theme["palette"]
            .get(name)
            .cloned()
            .with_context(|| format!("{path}: unknown color '{name}'"))
    }

    fn resolve(&self, source: &Object, path: &str, lines: Location) -> Result<Object> {
        let mut out = source.clone();
        for (key, v) in &mut out {
            let field = format!("{path}.{key}");
            let origin = lines.child(key);
            let at = format!("{origin}: {field}");
            match key.as_str() {
                "labels" => {
                    for (id, label) in mapping(v, &at)? {
                        let at = format!("{}: {field}.{id}", origin.child(id));
                        ensure!(
                            id.parse::<i32>()
                                .is_ok_and(|n| n > 0 && n.to_string() == *id),
                            "{at} needs positive workspace numbers"
                        );
                        ensure!(
                            label.as_str().is_some_and(
                                |s| !s.trim().is_empty() && !s.contains(char::is_control)
                            ),
                            "{at} needs a single line of text"
                        );
                    }
                }
                "font" => {
                    ensure!(
                        v.as_str().is_some_and(|s| !s.trim().is_empty()),
                        "{at} must name a font"
                    );
                    if v == "system" {
                        *v = "monospace".into();
                    }
                }
                "background" if v.is_array() => {
                    let stops = v.as_array_mut().unwrap();
                    ensure!(stops.len() == 2, "{at} needs two gradient colors");
                    for stop in stops {
                        *stop = self.color(stop, &at)?;
                    }
                }
                "background" | "color" | "active_color" | "urgent_color" | "border_color"
                | "shadow_color" | "accent" | "line" | "muted" => *v = self.color(v, &at)?,
                "states" => {
                    let states = mapping(v, &at)?;
                    let mut result = Object::new();
                    for (state, settings) in states {
                        let path = format!("{field}.{state}");
                        result.insert(
                            state.clone(),
                            self.resolve(mapping(settings, &path)?, &path, origin.child(state))?
                                .into(),
                        );
                    }
                    *v = result.into();
                }
                "rules" => {
                    let rules = v
                        .as_array_mut()
                        .with_context(|| format!("{at} must be a list"))?;
                    for (i, rule) in rules.iter_mut().enumerate() {
                        let path = format!("{field}[{i}]");
                        let rule_origin = origin.child(&i.to_string());
                        mapping(rule, &path)?;
                        validate_match(
                            &rule["when"],
                            &format!("{}: {path}.when", rule_origin.child("when")),
                        )?;
                        let set = format!("{path}.set");
                        let paint = self.resolve(
                            mapping(&rule["set"], &set)?,
                            &set,
                            rule_origin.child("set"),
                        )?;
                        ensure!(
                            !paint.is_empty(),
                            "{}: {set} must change a style property",
                            rule_origin.child("set")
                        );
                        rule["set"] = paint.into();
                    }
                }
                "popup" | "clock" | "workspaces" => {
                    *v = self.resolve(mapping(v, &at)?, &field, origin)?.into();
                }
                _ => {}
            }
        }
        Ok(out)
    }

    fn layer(&self, mut settings: Document, path: &str) -> Result<Document> {
        let preset = settings.take("style");
        let direct = settings.resolve_fields(|fields, lines| self.resolve(fields, path, lines))?;
        let Some(preset) = preset else {
            return Ok(direct);
        };
        let mut result = preset
            .value()
            .as_str()
            .and_then(|name| self.presets.get(name))
            .with_context(|| {
                preset
                    .root()
                    .at(format!("{path}.style"))
                    .error(format!("unknown style {}", preset.value()))
            })?
            .clone();
        result.overlay(direct);
        Ok(result)
    }

    pub fn island(&mut self, entry: &Document, path: &str, names: &[String]) -> Result<Object> {
        let defaults = self.layer(entry.section("defaults")?, &format!("{path}.defaults"))?;
        for name in names {
            self.groups.insert(name.clone(), defaults.clone());
        }
        let mut surface = self.surface.clone();
        let mut direct = entry.value().clone();
        direct.retain(|k, _| Scope::Island.allows(k));
        surface.extend(self.resolve(&direct, path, entry.root())?);
        Ok(surface)
    }

    pub fn widget(
        &self,
        name: &str,
        definition: &Document,
        overrides: &Document,
    ) -> Result<Document> {
        let extract = |settings: &Document, path: &str| {
            let mut layer = settings.clone();
            layer.retain(|key| Scope::Widget.allows(key) || key == "style");
            if let Some(popup) = layer.take("popup") {
                let mut popup = popup.into_mapping()?;
                popup.retain(|key| Scope::Popup.allows(key));
                layer.insert("popup", popup.into_node());
            }
            self.layer(layer, path)
        };
        let mut result = extract(definition, name)?;
        result.overlay(self.defaults.clone());
        if let Some(group) = self.groups.get(name) {
            result.overlay(group.clone());
        }
        result.overlay(extract(overrides, &format!("widgets.{name}"))?);
        Ok(result)
    }
}

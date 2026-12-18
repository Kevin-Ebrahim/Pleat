use super::{Scope, theme};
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

// States and panel settings inherit individual fields. Lists are replaced wholesale.
fn merge(base: &mut Object, layer: &Object) {
    for (key, v) in layer {
        if let Some(existing) = base.get_mut(key).and_then(Value::as_object_mut)
            && let Some(extra) = v.as_object()
        {
            merge(existing, extra);
        } else {
            base.insert(key.clone(), v.clone());
        }
    }
}

pub struct Styles {
    pub theme: Value,
    pub bar: Object,
    surface: Object,
    presets: HashMap<String, Object>,
    defaults: Object,
    groups: HashMap<String, Object>,
}

impl Styles {
    pub fn new(data: &Object, files: &mut Files) -> Result<Self> {
        let mut styles = Self {
            theme: theme::resolve(section(data, "theme", "theme")?, files)?,
            bar: Object::new(),
            surface: Object::new(),
            presets: HashMap::new(),
            defaults: Object::new(),
            groups: HashMap::new(),
        };
        for (name, settings) in section(data, "styles", "styles")? {
            ensure!(
                !name.trim().is_empty(),
                "styles needs a nonempty style name"
            );
            let path = format!("styles.{name}");
            styles.presets.insert(
                name.clone(),
                styles.resolve(mapping(settings, &path)?, &path)?,
            );
        }
        styles.defaults =
            styles.layer(section(data, "defaults", "defaults")?.clone(), "defaults")?;
        styles.bar = styles.resolve(section(data, "bar", "bar")?, "bar")?;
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

    fn resolve(&self, source: &Object, path: &str) -> Result<Object> {
        let mut out = source.clone();
        for (key, v) in &mut out {
            let at = format!("{path}.{key}");
            match key.as_str() {
                "labels" => {
                    for (id, label) in mapping(v, &at)? {
                        ensure!(
                            id.parse::<i32>()
                                .is_ok_and(|n| n > 0 && n.to_string() == *id),
                            "{at} needs positive workspace numbers"
                        );
                        ensure!(
                            label.as_str().is_some_and(
                                |s| !s.trim().is_empty() && !s.contains(char::is_control)
                            ),
                            "{at}.{id} needs a single line of text"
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
                        let path = format!("{at}.{state}");
                        result.insert(
                            state.clone(),
                            self.resolve(mapping(settings, &path)?, &path)?.into(),
                        );
                    }
                    *v = result.into();
                }
                "rules" => {
                    let rules = v
                        .as_array_mut()
                        .with_context(|| format!("{at} must be a list"))?;
                    for (i, rule) in rules.iter_mut().enumerate() {
                        let path = format!("{at}[{i}]");
                        mapping(rule, &path)?;
                        validate_match(&rule["when"], &format!("{path}.when"))?;
                        let set = format!("{path}.set");
                        let paint = self.resolve(mapping(&rule["set"], &set)?, &set)?;
                        ensure!(!paint.is_empty(), "{set} must change a style property");
                        rule["set"] = paint.into();
                    }
                }
                "popup" | "clock" | "workspaces" => {
                    *v = self.resolve(mapping(v, &at)?, &at)?.into();
                }
                _ => {}
            }
        }
        Ok(out)
    }

    fn layer(&self, mut settings: Object, path: &str) -> Result<Object> {
        let mut result = match settings.shift_remove("style") {
            Some(name) => name
                .as_str()
                .and_then(|n| self.presets.get(n))
                .with_context(|| format!("{path}.style: unknown style {name}"))?
                .clone(),
            None => Object::new(),
        };
        merge(&mut result, &self.resolve(&settings, path)?);
        Ok(result)
    }

    pub fn island(&mut self, island: &Object, path: &str, names: &[String]) -> Result<Object> {
        let at = format!("{path}.defaults");
        let defaults = self.layer(section(island, "defaults", &at)?.clone(), &at)?;
        for name in names {
            self.groups.insert(name.clone(), defaults.clone());
        }
        let mut surface = self.surface.clone();
        let mut direct = island.clone();
        direct.retain(|k, _| Scope::Island.allows(k));
        surface.extend(self.resolve(&direct, path)?);
        Ok(surface)
    }

    pub fn widget(&self, name: &str, definition: &Object, overrides: &Object) -> Result<Object> {
        let extract = |settings: &Object, path: &str| {
            let mut layer = settings.clone();
            layer.retain(|k, _| Scope::Widget.allows(k) || k == "style");
            if let Some(popup) = layer.get_mut("popup") {
                let obj = popup
                    .as_object_mut()
                    .with_context(|| format!("{path}.popup must be a mapping"))?;
                obj.retain(|k, _| Scope::Popup.allows(k));
            }
            self.layer(layer, path)
        };
        let mut result = extract(definition, name)?;
        merge(&mut result, &self.defaults);
        if let Some(group) = self.groups.get(name) {
            merge(&mut result, group);
        }
        merge(
            &mut result,
            &extract(overrides, &format!("widgets.{name}"))?,
        );
        Ok(result)
    }
}

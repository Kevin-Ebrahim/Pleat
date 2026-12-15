use super::theme;
use crate::{Files, Object, fields, mapping, section};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::collections::HashMap;

const WORKSPACE_INDICATORS: &[&str] = &[
    "numbers",
    "dots",
    "bars",
    "pills",
    "frame",
    "underline",
    "aurora",
    "kanji",
    "roman",
    "custom",
];

#[derive(Clone, Copy, PartialEq)]
pub enum Scope {
    Bar,
    Clock,
    Workspaces,
    Island,
    Widget,
    Popup,
    Paint,
}

impl Scope {
    pub fn allows(self, key: &str) -> bool {
        use Scope::*;
        match key {
            "background" | "radius" | "border_color" | "border_width" => true,
            "font_size" | "letter_spacing" | "font_weight" => {
                matches!(self, Clock | Workspaces | Widget)
            }
            "font" => matches!(self, Clock | Workspaces | Widget | Popup),
            "color" => matches!(self, Clock | Workspaces | Widget | Paint | Popup),
            "opacity" => matches!(self, Widget | Paint),
            "visible" => matches!(self, Clock | Workspaces),
            "format" | "date_format" | "interactions" => self == Clock,
            "popup" => matches!(self, Widget | Clock),
            "indicator" | "count" | "visibility" | "show_occupancy" | "scroll" | "preview"
            | "labels" | "trackpad_speed" | "urgent_color" => self == Workspaces,
            "active_color" => matches!(self, Widget | Workspaces),
            "gap" => matches!(self, Bar | Workspaces | Island | Widget),
            "padding" => matches!(self, Clock | Workspaces | Island | Widget),
            "height" => matches!(self, Bar | Popup),
            "edge" | "top" | "clock" | "workspaces" => self == Bar,
            "size" | "show_label" | "states" | "rules" => self == Widget,
            "accent" | "muted" | "line" | "shadow_color" | "shadow_blur" | "shadow_offset"
            | "width" | "duration" => self == Popup,
            _ => false,
        }
    }
}

fn check_number(value: &Value, key: &str, scope: Scope, path: &str) -> Result<()> {
    let (low, high) = match key {
        "opacity" => (0, 1),
        "radius" => (0, 64),
        "border_width" => (0, 6),
        "size" => (10, 28),
        "padding" | "gap" | "shadow_blur" => (0, 48),
        "font_size" => (9, 22),
        "font_weight" => (1, 1000),
        "letter_spacing" => (-1, 8),
        "height" if scope == Scope::Popup => (120, 900),
        "height" => (34, 64),
        "edge" | "top" => (0, 128),
        "shadow_offset" => (-16, 16),
        "width" => (240, 800),
        "duration" => (0, 1000),
        _ => bail!("{path}: unknown number field"),
    };
    ensure!(
        (matches!(key, "opacity" | "letter_spacing") || value.is_i64())
            && value
                .as_f64()
                .is_some_and(|n| (low as f64..=high as f64).contains(&n)),
        "{path} must be {low}–{high}"
    );
    Ok(())
}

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
                styles.resolve(mapping(settings, &path)?, &path, Scope::Widget)?,
            );
        }
        styles.defaults =
            styles.layer(section(data, "defaults", "defaults")?.clone(), "defaults")?;
        styles.bar = styles.resolve(section(data, "bar", "bar")?, "bar", Scope::Bar)?;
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

    fn resolve(&self, source: &Object, path: &str, scope: Scope) -> Result<Object> {
        let mut out = source.clone();
        for (key, v) in &mut out {
            ensure!(scope.allows(key), "{path}: unknown option '{key}'");
            let at = format!("{path}.{key}");
            match key.as_str() {
                "visible" | "show_label" | "show_occupancy" | "scroll" => {
                    ensure!(v.is_boolean(), "{at} must be true or false")
                }
                "format" | "date_format" | "interactions" => {}
                "indicator" => ensure!(
                    v.as_str()
                        .is_some_and(|name| WORKSPACE_INDICATORS.contains(&name)),
                    "{at} needs one of {}",
                    WORKSPACE_INDICATORS.join(", ")
                ),
                "visibility" => ensure!(
                    matches!(v.as_str(), Some("fixed" | "occupied" | "dynamic")),
                    "{at} needs fixed, occupied or dynamic"
                ),
                "count" => ensure!(
                    v.as_u64().is_some_and(|n| (1..=30).contains(&n)),
                    "{at} needs an integer from 1 to 30"
                ),
                "trackpad_speed" => {
                    super::trackpad_speed(v).with_context(|| at.clone())?;
                }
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
                "preview" => ensure!(
                    matches!(v.as_str(), Some("windows" | "none")),
                    "{at} needs windows or none"
                ),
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
                    fields(
                        states,
                        &at,
                        &["active", "hover", "open", "pressed", "failed"],
                    )?;
                    let mut result = Object::new();
                    for (state, settings) in states {
                        let path = format!("{at}.{state}");
                        result.insert(
                            state.clone(),
                            self.resolve(mapping(settings, &path)?, &path, Scope::Paint)?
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
                        let path = format!("{at}[{i}]");
                        fields(mapping(rule, &path)?, &path, &["when", "set"])?;
                        validate_match(&rule["when"], &format!("{path}.when"))?;
                        let set = format!("{path}.set");
                        let paint =
                            self.resolve(mapping(&rule["set"], &set)?, &set, Scope::Paint)?;
                        ensure!(!paint.is_empty(), "{set} must change a style property");
                        rule["set"] = paint.into();
                    }
                }
                "popup" | "clock" | "workspaces" => {
                    let nested = match key.as_str() {
                        "popup" => Scope::Popup,
                        "clock" => Scope::Clock,
                        _ => Scope::Workspaces,
                    };
                    *v = self.resolve(mapping(v, &at)?, &at, nested)?.into();
                }
                _ => check_number(v, key, scope, &at)?,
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
        merge(&mut result, &self.resolve(&settings, path, Scope::Widget)?);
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
        surface.extend(self.resolve(&direct, path, Scope::Island)?);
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

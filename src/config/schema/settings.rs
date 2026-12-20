// The definition describes the controls a settings editor can offer. Only
// the resolved scalar values travel to a running widget.
use crate::{
    Object,
    config::{Diagnostic, Document, Field, Site, compose::Resets},
    mapping,
};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::collections::BTreeMap;

#[derive(Clone, Copy, PartialEq)]
enum Type {
    Boolean,
    Integer,
    Number,
    String,
    Choice,
}

use Type::*;
const TYPES: &[(&str, Type)] = &[
    ("boolean", Boolean),
    ("integer", Integer),
    ("number", Number),
    ("string", String),
    ("choice", Choice),
];

// The schema accepts 1.0 as an integer. Widen before subtracting the step base.
fn integer(value: &Value) -> Option<i64> {
    let n = value.as_f64()?;
    let whole = n as i32;
    (f64::from(whole) == n).then_some(i64::from(whole))
}

fn exceeds(left: &Value, right: &Value) -> bool {
    let (Value::Number(left), Value::Number(right)) = (left, right) else {
        return false;
    };
    // Distinct integers can round to the same f64 above 2^53. Break ties
    // with the exact integer, including when one bound is a float.
    let key = |number: &serde_json::Number| {
        let float = number.as_f64().unwrap();
        (float, number.as_i128().unwrap_or(float as i128))
    };
    key(left) > key(right)
}

impl Type {
    fn parse(spec: &Value, at: &Field) -> Result<Self> {
        TYPES
            .iter()
            .find_map(|(name, kind)| (spec["type"] == *name).then_some(*kind))
            .with_context(|| {
                at.child("type")
                    .error("expected boolean, integer, number, string or choice")
            })
    }

    fn fields(self) -> &'static [&'static str] {
        match self {
            Integer => &["min", "max", "step"],
            Number => &["min", "max"],
            Choice => &["options"],
            _ => &[],
        }
    }

    fn scalar(self) -> Value {
        match self {
            Boolean => json!({"type":"boolean"}),
            Integer => json!({"type":"integer","minimum":i32::MIN,"maximum":i32::MAX}),
            Number => json!({"type":"number"}),
            String | Choice => json!({"type":"string"}),
        }
    }

    fn schema(self, tag: &str) -> Value {
        let mut schema = json!({
            "type":"object","required":["type","default"],"additionalProperties":false,
            "properties":{
                "type":{"const":tag},
                "label":{"type":"string","pattern":r"\S"},
                "description":{"type":"string","pattern":r"\S"},
                "default":self.scalar()
            }
        });
        for &key in self.fields() {
            schema["properties"][key] = match key {
                "step" => json!({"type":"integer","minimum":1,"maximum":i32::MAX}),
                "options" => json!({"type":"object","minProperties":1,
                    "propertyNames":{"pattern":r"\S"},
                    "additionalProperties":{"type":"string","pattern":r"\S"}}),
                _ => self.scalar(),
            };
        }
        if self == Choice {
            schema["required"] = json!(["type", "default", "options"]);
        }
        schema
    }

    fn argument(self, raw: &str) -> Value {
        match self {
            String | Choice => raw.into(),
            Boolean => raw
                .trim()
                .parse::<bool>()
                .map(Value::Bool)
                .unwrap_or_else(|_| raw.into()),
            Integer | Number => {
                crate::config::document::argument_number(raw).unwrap_or_else(|| raw.into())
            }
        }
    }

    fn check_type(self, value: &Value) -> Result<(), &'static str> {
        match self {
            Boolean if !value.is_boolean() => Err("expected true or false"),
            Integer if integer(value).is_none() => Err("expected a 32-bit integer"),
            Number if !value.is_number() => Err("expected a number"),
            String | Choice if !value.is_string() => Err("expected text"),
            _ => Ok(()),
        }
    }

    // Saved values have their own site. A command-line argument instead
    // points to the declaration of the specific constraint it violates.
    fn check_value(
        self,
        spec: &Value,
        value: &Value,
        site: impl Fn(&str) -> Site,
    ) -> Result<(), Diagnostic> {
        self.check_type(value)
            .map_err(|reason| site("type").error(reason))?;
        let (min, max) = (&spec["min"], &spec["max"]);
        if exceeds(min, value) {
            return Err(site("min").error(format!("must be at least {min}")));
        }
        if exceeds(value, max) {
            return Err(site("max").error(format!("must be at most {max}")));
        }
        if let Some(step) = integer(&spec["step"]) {
            let base = integer(min).unwrap_or(0);
            if (integer(value).unwrap() - base) % step != 0 {
                return Err(
                    site("step").error(format!("must follow step {step} starting at {base}"))
                );
            }
        }
        if self == Choice {
            let options = spec["options"].as_object().unwrap();
            if !options.contains_key(value.as_str().unwrap()) {
                return Err(site("options").error(format!(
                    "expected one of {}",
                    options.keys().cloned().collect::<Vec<_>>().join(", ")
                )));
            }
        }
        Ok(())
    }

    fn check_spec(self, spec: &Value, at: &Field) -> Result<()> {
        let fields = mapping(spec, &at.to_string())?;
        for (key, value) in fields {
            let field = at.child(key);
            match key.as_str() {
                "type" | "default" => (),
                "label" | "description" => {
                    ensure!(nonblank(value), field.error("needs nonempty text"))
                }
                k if !self.fields().contains(&k) => {
                    anyhow::bail!(field.error("unknown option for this setting type"))
                }
                "step" => ensure!(
                    integer(value).is_some_and(|v| v > 0),
                    field.error("expected a positive integer")
                ),
                "min" | "max" => self
                    .check_type(value)
                    .map_err(|reason| field.error(reason))?,
                _ => (),
            }
        }
        if self == Choice {
            let field = at.child("options");
            let options = spec["options"]
                .as_object()
                .filter(|o| !o.is_empty())
                .with_context(|| field.error("expected a mapping of choices to labels"))?;
            for (name, label) in options {
                ensure!(
                    !name.trim().is_empty() && nonblank(label),
                    field.child(name).error("needs a nonempty name and label")
                );
            }
        }
        ensure!(
            !exceeds(&spec["min"], &spec["max"]),
            at.child("max")
                .error("must be at least min")
                .related(at.child("min"))
        );
        let default = at.child("default");
        let value = fields
            .get("default")
            .with_context(|| default.error("is required"))?;
        Ok(self.check_value(spec, value, |_| default.site())?)
    }
}

fn nonblank(value: &Value) -> bool {
    value.as_str().is_some_and(|s| !s.trim().is_empty())
}

pub(super) fn schema(declarations: bool) -> Value {
    let items = if declarations {
        let types = TYPES
            .iter()
            .map(|(name, kind)| kind.schema(name))
            .collect::<Vec<_>>();
        json!({"oneOf":types})
    } else {
        json!({"type":["number","string","boolean"]})
    };
    json!({"type":"object","propertyNames":{"pattern":"^[a-z][a-z0-9_]*$"},"additionalProperties":items})
}

pub(super) fn validate(value: &Value, at: &Field, instance: Option<&str>) -> Result<()> {
    for (key, v) in mapping(value, &at.to_string())? {
        let field = at.child(key);
        ensure!(
            key.starts_with(|c: char| c.is_ascii_lowercase())
                && key
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_'),
            field.error("expected a lowercase setting name, e.g. count_step")
        );
        if let Some(name) = instance {
            ensure!(
                v.is_boolean() || v.is_number() || v.is_string(),
                field
                    .error("expected a boolean, number or text")
                    .reject(name, key, v, None)
            );
        } else {
            ensure!(v.is_object(), field.error("expected a setting declaration"));
            Type::parse(v, &field)?.check_spec(v, &field)?;
        }
    }
    Ok(())
}

pub enum Origin {
    Temporary,
    Default,
    Reset(Site),
    Override(Site),
}

impl Origin {
    fn default_for(name: &str, key: &str, resets: &Resets) -> Self {
        let path = ["widgets", name, "settings", key];
        for (prefix, removed, site) in resets.iter().rev() {
            if prefix.len() <= path.len()
                && prefix.iter().zip(path).all(|(a, b)| a == b)
                && path[prefix.len()..]
                    .iter()
                    .try_fold(removed, |v, field| v.get(*field))
                    .is_some()
            {
                return Self::Reset(site.clone());
            }
        }
        Self::Default
    }
}

// A command error points to the value itself, even when a reset restored it.
enum ValueSite {
    Temporary(Site, std::string::String),
    Default(Site),
    Override(Site),
}

#[derive(Default)]
pub(crate) struct Values {
    data: Object,
    pub(crate) declarations: Object,
    sites: BTreeMap<std::string::String, ValueSite>,
}

impl Values {
    pub(crate) fn data(&self) -> &Object {
        &self.data
    }

    fn insert(&mut self, key: &str, spec: &Value, value: &Value, site: ValueSite) {
        let value = if spec["type"] == "integer" {
            Value::from(integer(value).unwrap())
        } else {
            value.clone()
        };
        self.data.insert(key.into(), value);
        self.sites.insert(key.into(), site);
    }

    pub(crate) fn command_error(&self, key: &str, message: &str) -> Diagnostic {
        match &self.sites[key] {
            ValueSite::Default(site) | ValueSite::Override(site) => site.error(message),
            ValueSite::Temporary(site, name) => {
                site.error(message)
                    .reject(name, key, &self.data[key], self.declarations.get(key))
            }
        }
    }

    pub(crate) fn into_parts(
        self,
        name: &str,
        resets: &Resets,
    ) -> (Object, BTreeMap<std::string::String, Origin>) {
        let origins = self
            .sites
            .into_iter()
            .map(|(key, site)| {
                let origin = match site {
                    ValueSite::Temporary(..) => Origin::Temporary,
                    ValueSite::Override(site) => Origin::Override(site),
                    ValueSite::Default(_) => Origin::default_for(name, &key, resets),
                };
                (key, origin)
            })
            .collect();
        (self.data, origins)
    }
}

#[derive(Clone, Debug, serde::Serialize, serde::Deserialize)]
pub struct RejectedSetting {
    pub instance: std::string::String,
    pub key: std::string::String,
    pub site: Site,
    #[serde(rename = "receivedJson", with = "literal")]
    pub received: Value,
    pub reason: std::string::String,
    #[serde(
        default,
        rename = "specJson",
        with = "literal",
        skip_serializing_if = "Option::is_none"
    )]
    pub spec: Option<Value>,
}

// JSON literals cross the private QML interface as strings so JavaScript
// cannot round numbers in values, bounds or choices.
pub mod literal {
    use serde::{Deserialize, Deserializer, Serialize, Serializer, de::DeserializeOwned};

    pub fn serialize<T: Serialize, S: Serializer>(
        value: &T,
        serializer: S,
    ) -> Result<S::Ok, S::Error> {
        let text = serde_json::to_string(value).map_err(serde::ser::Error::custom)?;
        serializer.serialize_str(&text)
    }

    pub fn deserialize<'de, T: DeserializeOwned, D: Deserializer<'de>>(
        input: D,
    ) -> Result<T, D::Error> {
        serde_json::from_str(&String::deserialize(input)?).map_err(serde::de::Error::custom)
    }
}

impl Diagnostic {
    fn reject(mut self, name: &str, key: &str, received: &Value, spec: Option<&Value>) -> Self {
        self.rejection = Some(Box::new(RejectedSetting {
            instance: name.into(),
            key: key.into(),
            site: self.site.clone(),
            received: received.clone(),
            reason: self.message.clone(),
            spec: spec.cloned(),
        }));
        self
    }
}

impl std::fmt::Display for RejectedSetting {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(
            f,
            "{}.{} received {}",
            self.instance, self.key, self.received
        )
    }
}

pub(crate) fn resolve(
    name: &str,
    definition_id: &str,
    definition: &mut Document,
    overrides: &mut Document,
    temporary: &[std::string::String],
) -> Result<Values> {
    let specs = definition
        .take("settings")
        .map(|v| v.into_mapping())
        .transpose()?;
    let supplied = overrides
        .take("settings")
        .map(|v| v.into_mapping())
        .transpose()?;
    let mut values = Values::default();
    if let Some(specs) = &specs {
        let root = specs.root().at(format!("{definition_id}.settings"));
        for (key, spec) in specs.value() {
            values.insert(
                key,
                spec,
                &spec["default"],
                ValueSite::Default(root.child(key).child("default").site()),
            );
        }
    }
    if let Some(supplied) = supplied {
        let root = supplied.root().at(format!("widgets.{name}.settings"));
        for (key, value) in supplied.value() {
            let field = root.child(key);
            let spec = specs
                .as_ref()
                .and_then(|doc| doc.value().get(key))
                .ok_or_else(|| {
                    field
                        .error("unknown widget setting")
                        .reject(name, key, value, None)
                })?;
            Type::parse(spec, &field)?
                .check_value(spec, value, |_| field.site())
                .map_err(|error| error.reject(name, key, value, Some(spec)))?;
            values.insert(key, spec, value, ValueSite::Override(field.site()));
        }
    }
    for option in temporary {
        let (key, raw) = option
            .split_once('=')
            .filter(|(key, _)| !key.is_empty())
            .with_context(|| format!("Invalid --set {option:?}, use --set key=value"))?;
        let (doc, spec) = specs
            .as_ref()
            .and_then(|doc| doc.value().get(key).map(|spec| (doc, spec)))
            .with_context(|| format!("Unknown setting '{key}' (received {raw:?})"))?;
        let field = doc
            .root()
            .at(format!("{definition_id}.settings"))
            .child(key);
        let kind = Type::parse(spec, &field)?;
        let value = kind.argument(raw);
        kind.check_value(spec, &value, |constraint| field.child(constraint).site())
            .map_err(|error| error.reject(name, key, &value, Some(spec)))?;
        values.insert(
            key,
            spec,
            &value,
            ValueSite::Temporary(field.site(), name.into()),
        );
    }
    values.declarations = specs.map(Document::into_value).unwrap_or_default();
    Ok(values)
}

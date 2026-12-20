use super::{Document, Field, Site, compose, styles::Styles};
use crate::{
    Files, mapping, text,
    widgets::{Reference, ReferenceKind},
};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, BTreeSet},
    path::Path,
};

pub struct Layout {
    pub inputs: Files,
    pub profile: Option<String>,
    pub styles: Styles,
    pub islands: Vec<Value>,
    pub references: Vec<Reference>,
    pub explicit_buttons: usize,
    pub explicit_islands: usize,
    pub resets: compose::Resets,
    pub clock_placed: bool,
    pub overrides: Document,
    pub clock: Document,
    pub reduced: bool,
    pub trackpad_speed: f64,
}

const ELEMENTS: [(&str, &str); 2] = [("bar.workspaces", "left"), ("bar.clock", "center")];

fn dynamic(
    island: &str,
    value: &Value,
    path: &Field,
    record: &mut impl FnMut(&str, ReferenceKind, Site),
) -> Result<Value> {
    let options = mapping(value, &path.to_string())?;
    let mut seen = BTreeSet::new();
    let mut add =
        |value: &Value, path: &Field, label, kind: &dyn Fn(usize) -> ReferenceKind| -> Result<()> {
            let ids = value
                .as_array()
                .with_context(|| format!("{path} needs a list of widget IDs"))?;
            for (index, id) in ids.iter().enumerate() {
                let name = id
                    .as_str()
                    .with_context(|| format!("{path} needs widget IDs"))?;
                let field = path.index(index);
                ensure!(
                    seen.insert((label, name.to_owned())),
                    field.error(format!("duplicate {label} '{name}'"))
                );
                record(name, kind(index), field.site());
            }
            Ok(())
        };
    let at = path.child("activities");
    if let Some(sides) = value["activities"].as_object() {
        for (side, ids) in sides {
            add(ids, &at.child(side), "activity", &|index| {
                ReferenceKind::Activity {
                    island: island.into(),
                    index,
                    side: Some(side.clone()),
                }
            })?;
        }
    } else {
        add(&value["activities"], &at, "activity", &|index| {
            ReferenceKind::Activity {
                island: island.into(),
                index,
                side: None,
            }
        })?;
    }
    if let Some(ids) = options.get("feedback") {
        add(ids, &path.child("feedback"), "feedback", &|_| {
            ReferenceKind::Feedback
        })?;
    }
    let mut dynamic = value.clone();
    dynamic["mode"] = json!("compact");
    Ok(dynamic)
}

fn definition_id<'a>(overrides: &'a Document, name: &'a str) -> &'a str {
    // Built-in bar elements have reserved identities. A saved `use` with
    // the same spelling cannot redirect an activity or a shortcut.
    if Layout::is_bar_element(name) {
        return name;
    }
    overrides
        .value()
        .get(name)
        .and_then(|settings| settings["use"].as_str())
        .unwrap_or(name)
}

impl Layout {
    pub(crate) fn is_bar_element(name: &str) -> bool {
        ELEMENTS.iter().any(|(id, _)| *id == name)
    }

    pub fn definition_id<'a>(&'a self, name: &'a str) -> &'a str {
        definition_id(&self.overrides, name)
    }

    pub fn buttons(&self) -> impl Iterator<Item = &String> {
        self.references
            .iter()
            .filter(|r| {
                matches!(r.kind, ReferenceKind::Button { .. }) && !Self::is_bar_element(&r.instance)
            })
            .map(|r| &r.instance)
    }

    pub fn activities(&self) -> impl Iterator<Item = &Reference> {
        self.references
            .iter()
            .filter(|r| matches!(r.kind, ReferenceKind::Activity { .. }))
    }

    // Personal packages can reference one another before the first layout exists.
    pub(crate) fn empty(path: &Path, files: &mut Files) -> Result<Self> {
        let fields = [
            ("theme".into(), json!({"source": "custom"})),
            ("islands".into(), json!([])),
        ];
        let document = Document::generated(path, fields.into_iter().collect());
        let styles = Styles::new(&document, files)?;
        Self::resolve(document, styles, None)
    }

    // Use the same layout and style resolution as a saved layout, without
    // creating a file or inheriting the author's placements and profiles.
    pub(crate) fn preview(
        path: &Path,
        id: &str,
        definition: &Document,
        theme_source: &str,
        files: &mut Files,
        overrides: &[String],
    ) -> Result<Self> {
        let activity = definition.value().contains_key("activity");
        let mut islands = Vec::new();
        if activity {
            islands.push(json!({"position":"center", "widgets":["bar.clock"], "dynamic":{"activities":[id]}}));
        }
        // A command activity needs a button even while its status is inactive.
        if !activity || definition.value().contains_key("status") {
            let position = if activity { "right" } else { "center" };
            islands.push(json!({"position":position, "widgets":[id]}));
        }
        let mut settings = crate::Object::new();
        for option in overrides {
            let (key, raw) = option.split_once('=').context("use --set key=value")?;
            let spec = definition
                .value()
                .get("settings")
                .and_then(|s| s.get(key))
                .with_context(|| format!("Unknown setting '{key}' (received {raw:?})"))?;
            let value = match spec["type"].as_str() {
                Some("boolean" | "integer" | "number") => serde_json::from_str::<Value>(raw)
                    .ok()
                    .filter(|v| v.is_boolean() || v.is_number())
                    .unwrap_or_else(|| raw.into()),
                _ => raw.into(),
            };
            settings.insert(key.to_owned(), value);
        }
        let fields = [
            ("widgets".into(), json!({(id):{"settings":settings}})),
            ("theme".into(), json!({"source":theme_source})),
            ("islands".into(), Value::Array(islands)),
            (
                "bar".into(),
                json!({"workspaces":{"visible":false}, "clock":{"visible":activity}}),
            ),
        ]
        .into_iter()
        .collect();
        let document = Document::generated(path, fields);
        let styles = Styles::new(&document, files)?;
        Self::resolve(document, styles, None)
    }

    pub fn read(
        path: &Path,
        files: &mut Files,
        requested: Option<&str>,
        selected: &mut Option<String>,
    ) -> Result<Self> {
        let mut inputs = Files::new();
        let composed = compose::load(path, &mut inputs, requested, selected);
        // Failed imports still need watches so the bar can recover.
        for input in &inputs {
            crate::assets::watch_asset(input, files);
        }
        let (document, profile, resets) = composed?;
        let mut style_inputs = Files::new();
        let styles = Styles::new(&document, &mut style_inputs);
        files.extend(style_inputs.iter().cloned());
        inputs.extend(style_inputs);
        let mut layout = Self::resolve(document, styles?, profile)?;
        layout.resets = resets;
        layout.inputs = inputs;
        Ok(layout)
    }

    fn resolve(
        mut document: Document,
        mut styles: Styles,
        profile: Option<String>,
    ) -> Result<Self> {
        let overrides = document.section("widgets")?;
        let mut references = Vec::new();
        let mut record = |name: &str, kind, site| {
            references.push(Reference {
                instance: name.to_owned(),
                definition: definition_id(&overrides, name).to_owned(),
                kind,
                site,
            })
        };
        let mut islands = vec![];
        let mut seen = BTreeMap::new();
        let mut ids = BTreeMap::new();
        let entries = document
            .take("islands")
            .with_context(|| document.root().at("islands").error("must be a list"))?;
        let island_list = entries.root().at("islands").site();
        let entries = entries.into_items()?;
        let data = document.value();
        for (i, entry) in entries.into_iter().enumerate() {
            let entry = entry.into_mapping()?;
            let at = entry.root().at(format!("islands[{i}]"));
            let island = entry.value();
            let default_id = format!("island-{}", i + 1);
            let id = text(island, "id", &default_id)
                .with_context(|| at.child("id").error("must be a nonempty name"))?;
            let id_field = at.child("id");
            if let Some(first) = ids.insert(id.to_owned(), id_field.site()) {
                return Err(first
                    .error(format!("duplicate island ID '{id}'"))
                    .related(id_field)
                    .into());
            }
            let position = text(island, "position", "right")?;
            let shape = text(island, "shape", "capsule")?;
            let widgets = island
                .get("widgets")
                .and_then(Value::as_array)
                .with_context(|| at.child("widgets").error("must be a nonempty list"))?;
            let mut members = Vec::new();
            for (j, w) in widgets.iter().enumerate() {
                let name = w
                    .as_str()
                    .with_context(|| format!("invalid widget ID {w}"))?;
                let placement = at.child("widgets").index(j);
                if let Some(first) = seen.insert(name.to_owned(), placement.site()) {
                    return Err(first
                        .error(format!("duplicate widget {name}"))
                        .related(placement)
                        .into());
                }
                record(
                    name,
                    ReferenceKind::Button {
                        island: id.into(),
                        position: position.into(),
                        index: j,
                    },
                    placement.site(),
                );
                members.push(name.to_owned());
            }
            let style = styles.island(&entry, &at.path, &members)?;
            let mut group =
                json!({"id":id,"position":position,"shape":shape,"widgets":widgets,"style":style});
            if let Some(options) = island.get("dynamic") {
                let field = at.child("dynamic");
                if position != "center" || members != ["bar.clock"] {
                    let mut error =
                        field.error("requires a center island containing only bar.clock");
                    if position != "center" && island.contains_key("position") {
                        error = error.related(at.child("position"));
                    }
                    if members != ["bar.clock"] {
                        error = error.related(at.child("widgets"));
                    }
                    return Err(error.into());
                }
                group["dynamic"] = dynamic(id, options, &field, &mut record)?;
            }
            islands.push(group);
        }
        let mut implicit = vec![];
        let visibility = |name: &str| {
            document
                .root()
                .child("bar")
                .child(&name[4..])
                .child("visible")
                .at(format!("{name}.visible"))
        };
        for (name, position) in ELEMENTS {
            let mut skin = styles.bar[&name[4..]].clone();
            if skin["visible"] == false {
                if let Some(placement) = seen.get(name) {
                    return Err(placement
                        .error(format!("{name} is hidden but also placed in an island"))
                        .related(visibility(name))
                        .into());
                }
            } else if !seen.contains_key(name) {
                if let Some(id) = ids.get(name) {
                    return Err(id.error(format!("duplicate island ID '{name}'")).into());
                }
                skin["padding"] = 0.into();
                implicit.push(json!({"id":name,"position":position,"shape":"capsule","widgets":[name],"style":skin}));
            }
        }
        let explicit_islands = islands.len();
        implicit.extend(islands);
        ensure!(
            !implicit.is_empty(),
            ELEMENTS.into_iter().fold(
                island_list.error("layout needs at least one visible island"),
                |error, (name, _)| error.related(visibility(name))
            )
        );

        // A saved use remains a dependency even when a built-in owns the runtime ID.
        for (id, value) in overrides.value() {
            if let Some(definition) = value["use"].as_str() {
                let site = overrides
                    .root()
                    .child(id)
                    .child("use")
                    .at(format!("widgets.{id}.use"))
                    .site();
                references.push(Reference {
                    instance: id.clone(),
                    definition: definition.into(),
                    kind: ReferenceKind::DefinitionUse,
                    site,
                });
            }
        }

        Ok(Self {
            inputs: Files::new(),
            profile,
            styles,
            islands: implicit,
            clock_placed: seen.contains_key("bar.clock"),
            explicit_buttons: seen.len(),
            references,
            explicit_islands,
            resets: vec![],
            reduced: data
                .get("reduced_motion")
                .and_then(Value::as_bool)
                .unwrap_or(false),
            trackpad_speed: data
                .get("trackpad_speed")
                .and_then(Value::as_f64)
                .unwrap_or(2.0),
            overrides,
            clock: document.section("bar")?.section("clock")?,
        })
    }
}

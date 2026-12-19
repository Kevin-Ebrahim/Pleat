use super::{Document, Field, Site, compose, styles::Styles};
use crate::{Files, mapping, text};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{collections::BTreeMap, path::Path};

pub struct Layout {
    pub profile: Option<String>,
    pub styles: Styles,
    pub islands: Vec<Value>,
    pub names: Vec<String>,
    pub placements: BTreeMap<String, Site>,
    pub explicit_islands: usize,
    pub resets: compose::Resets,
    pub activities: BTreeMap<String, Site>,
    pub feedback: BTreeMap<String, Site>,
    pub clock_placed: bool,
    pub overrides: Document,
    pub clock: Document,
    pub reduced: bool,
    pub trackpad_speed: f64,
}

const ELEMENTS: [(&str, &str); 2] = [("bar.workspaces", "left"), ("bar.clock", "center")];

fn add_ids(
    value: &Value,
    path: &Field,
    label: &str,
    seen: &mut BTreeMap<String, Site>,
) -> Result<()> {
    let ids = value
        .as_array()
        .with_context(|| format!("{path} needs a list of widget IDs"))?;
    for (index, id) in ids.iter().enumerate() {
        let name = id
            .as_str()
            .with_context(|| format!("{path} needs widget IDs"))?;
        ensure!(
            seen.insert(name.to_owned(), path.index(index).site())
                .is_none(),
            path.index(index)
                .error(format!("duplicate {label} '{name}'"))
        );
    }
    Ok(())
}

fn dynamic(
    value: &Value,
    path: &Field,
    activities: &mut BTreeMap<String, Site>,
    feedback: &mut BTreeMap<String, Site>,
) -> Result<Value> {
    let options = mapping(value, &path.to_string())?;
    let at = path.child("activities");
    if let Some(sides) = value["activities"].as_object() {
        for (side, ids) in sides {
            add_ids(ids, &at.child(side), "activity", activities)?;
        }
    } else {
        add_ids(&value["activities"], &at, "activity", activities)?;
    }
    if let Some(ids) = options.get("feedback") {
        add_ids(ids, &path.child("feedback"), "feedback", feedback)?;
    }
    let mut dynamic = value.clone();
    dynamic["mode"] = json!("compact");
    Ok(dynamic)
}

impl Layout {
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

    pub fn read(path: &Path, files: &mut Files, requested: Option<&str>) -> Result<Self> {
        let (document, profile, resets) = compose::load(path, files, requested)?;
        let styles = Styles::new(&document, files)?;
        let mut layout = Self::resolve(document, styles, profile)?;
        layout.resets = resets;
        Ok(layout)
    }

    fn resolve(
        mut document: Document,
        mut styles: Styles,
        profile: Option<String>,
    ) -> Result<Self> {
        let mut names = vec![];
        let mut activities = BTreeMap::new();
        let mut feedback = BTreeMap::new();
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
                if !ELEMENTS.iter().any(|(id, _)| *id == name) {
                    names.push(name.to_owned());
                }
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
                group["dynamic"] = dynamic(options, &field, &mut activities, &mut feedback)?;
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

        Ok(Self {
            profile,
            styles,
            islands: implicit,
            clock_placed: seen.contains_key("bar.clock"),
            placements: seen,
            explicit_islands,
            resets: vec![],
            names,
            activities,
            feedback,
            reduced: data
                .get("reduced_motion")
                .and_then(Value::as_bool)
                .unwrap_or(false),
            trackpad_speed: data
                .get("trackpad_speed")
                .and_then(Value::as_f64)
                .unwrap_or(2.0),
            overrides: document.section("widgets")?,
            clock: document.section("bar")?.section("clock")?,
        })
    }
}

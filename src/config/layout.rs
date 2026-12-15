use super::{
    read,
    styles::{Scope, Styles},
};
use crate::{Files, Object, mapping, section, text};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{collections::HashSet, path::Path};

pub struct Layout {
    pub styles: Styles,
    pub islands: Vec<Value>,
    pub names: Vec<String>,
    pub clock_placed: bool,
    pub overrides: Object,
    pub reduced: Value,
    pub trackpad_speed: f64,
}

const ELEMENTS: [(&str, &str); 2] = [("bar.workspaces", "left"), ("bar.clock", "center")];

fn dynamic(value: &Value, path: &str) -> Result<Value> {
    let options = mapping(value, path)?;
    crate::fields(
        options,
        path,
        &["mode", "activities", "feedback", "feedback_ms"],
    )?;
    ensure!(
        options.get("mode").is_none_or(|mode| mode == "compact"),
        "{path}.mode must be compact"
    );
    for (key, label) in [("activities", "activity"), ("feedback", "feedback")] {
        if key == "feedback" && !options.contains_key(key) {
            continue;
        }
        let ids = value[key]
            .as_array()
            .with_context(|| format!("{path}.{key} needs a list of widget IDs"))?;
        ensure!(
            key == "feedback" || !ids.is_empty(),
            "{path}.{key} needs a nonempty list of widget IDs"
        );
        let mut seen = HashSet::new();
        for id in ids {
            let name = id
                .as_str()
                .filter(|name| !name.trim().is_empty())
                .with_context(|| format!("{path}.{key} needs widget IDs"))?;
            ensure!(seen.insert(name), "{path}: duplicate {label} '{name}'");
        }
    }
    if let Some(duration) = options.get("feedback_ms") {
        ensure!(
            matches!(duration.as_u64(), Some(1..=60000)),
            "{path}.feedback_ms must be an integer from 1 to 60000"
        );
    }
    let mut dynamic = value.clone();
    dynamic["mode"] = json!("compact");
    Ok(dynamic)
}

impl Layout {
    pub fn read(path: &Path, files: &mut Files) -> Result<Self> {
        let data = read(path)?;
        crate::fields(
            &data,
            &path.display().to_string(),
            &[
                "theme",
                "styles",
                "bar",
                "islands",
                "defaults",
                "widgets",
                "reduced_motion",
                "trackpad_speed",
            ],
        )?;
        let mut styles = Styles::new(&data, files)?;
        let mut names = vec![];
        let mut islands = vec![];
        let mut seen = HashSet::new();
        let mut ids = HashSet::new();
        let options = data
            .get("islands")
            .and_then(Value::as_array)
            .context("islands must be a list")?;
        for (i, entry) in options.iter().enumerate() {
            let at = format!("islands[{i}]");
            let island = mapping(entry, &at)?;
            for k in island.keys() {
                ensure!(
                    matches!(
                        k.as_str(),
                        "id" | "position" | "shape" | "widgets" | "defaults" | "dynamic"
                    ) || Scope::Island.allows(k),
                    "{at}: unknown option '{k}'"
                );
            }
            let default_id = format!("island-{}", i + 1);
            let id = text(island, "id", &default_id)
                .with_context(|| format!("{at}.id must be a nonempty name"))?;
            ensure!(ids.insert(id.to_owned()), "duplicate island ID '{id}'");
            let position = text(island, "position", "right")?;
            let shape = text(island, "shape", "capsule")?;
            ensure!(
                matches!(position, "left" | "center" | "right"),
                "{at}.position needs left, center or right"
            );
            ensure!(
                matches!(shape, "capsule" | "notch"),
                "{at}.shape needs capsule or notch"
            );
            let widgets = entry["widgets"]
                .as_array()
                .filter(|w| !w.is_empty())
                .with_context(|| format!("{at}.widgets must be a nonempty list"))?;
            let mut members = Vec::new();
            for w in widgets {
                let name = w
                    .as_str()
                    .with_context(|| format!("invalid widget ID {w}"))?;
                ensure!(seen.insert(name), "{at}: duplicate widget {name}");
                if !ELEMENTS.iter().any(|(id, _)| *id == name) {
                    names.push(name.to_owned());
                }
                members.push(name.to_owned());
            }
            let style = styles.island(island, &at, &members)?;
            let mut group =
                json!({"id":id,"position":position,"shape":shape,"widgets":widgets,"style":style});
            if let Some(options) = island.get("dynamic") {
                ensure!(
                    position == "center" && members == ["bar.clock"],
                    "{at}.dynamic requires a center island containing only bar.clock"
                );
                group["dynamic"] = dynamic(options, &format!("{at}.dynamic"))?;
            }
            islands.push(group);
        }
        let mut implicit = vec![];
        for (name, position) in ELEMENTS {
            let mut skin = styles.bar[&name[4..]].clone();
            if skin["visible"] == false {
                ensure!(
                    !seen.contains(name),
                    "{name} is hidden but also placed in an island"
                );
            } else if !seen.contains(name) {
                ensure!(!ids.contains(name), "duplicate island ID '{name}'");
                skin["padding"] = 0.into();
                implicit.push(json!({"id":name,"position":position,"shape":"capsule","widgets":[name],"style":skin}));
            }
        }
        implicit.extend(islands);
        ensure!(
            !implicit.is_empty(),
            "layout needs at least one visible island"
        );
        Ok(Self {
            styles,
            islands: implicit,
            clock_placed: seen.contains("bar.clock"),
            names,
            overrides: section(&data, "widgets", "widgets")?.clone(),
            reduced: data.get("reduced_motion").cloned().unwrap_or(false.into()),
            trackpad_speed: data
                .get("trackpad_speed")
                .map(super::trackpad_speed)
                .transpose()?
                .unwrap_or(2.0),
        })
    }
}

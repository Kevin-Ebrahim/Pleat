mod controls;
mod icons;

use crate::{
    Files, Object, assets,
    config::{Configuration, Layout, Scope, read},
    mapping, section,
};
use anyhow::{Context, Result, bail, ensure};
use controls::Source;
use serde::Serialize;
use serde_json::Value;
use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
};

#[derive(Serialize)]
pub struct Widget {
    pub id: String,
    source: Source,
    #[serde(flatten)]
    settings: Object,
}

#[derive(Serialize)]
pub struct Entry {
    pub id: String,
    pub placed: bool,
    pub activity: bool,
    #[serde(flatten)]
    pub definition: Definition,
}

#[derive(Serialize)]
#[serde(untagged)]
pub enum Definition {
    Resolved { path: PathBuf, settings: Widget },
    Invalid { error: String },
}

pub fn entries(path: &Path, defaults: &Path) -> Result<Vec<Entry>> {
    Ok(Catalog::open(path, defaults, &mut Files::new())?.describe())
}

pub fn valid_widget_id(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .enumerate()
            .all(|(i, b)| b.is_ascii_lowercase() || b.is_ascii_digit() || i > 0 && b == b'-')
}

pub(crate) struct Catalog<'a> {
    path: &'a Path,
    directories: [PathBuf; 2],
    layout: Layout,
}

impl<'a> Catalog<'a> {
    pub fn open(path: &'a Path, defaults: &Path, files: &mut Files) -> Result<Self> {
        Ok(Self {
            path,
            directories: [path.with_file_name("widgets"), defaults.join("widgets")],
            layout: Layout::read(path, files)?,
        })
    }

    fn definition(&self, name: &str, files: &mut Files) -> Result<PathBuf> {
        ensure!(valid_widget_id(name), "invalid widget ID '{name}'");
        for dir in &self.directories {
            let path = dir.join(format!("{name}.yaml"));
            files.insert(path.clone());
            if path.is_file() {
                return Ok(path);
            }
        }
        bail!("{name}: no definition at widgets/{name}.yaml")
    }

    fn resolve(&self, name: &str, files: &mut Files) -> Result<(PathBuf, Widget)> {
        let path = self.definition(name, files)?;
        let def = read(&path)?;
        let overrides = section(&self.layout.overrides, name, name)?;
        let mut widget = self
            .settings(name, &def, overrides, &path, files)
            .with_context(|| {
                if overrides.is_empty() {
                    path.display().to_string()
                } else {
                    format!(
                        "{} with overrides in {}",
                        path.display(),
                        self.path.display()
                    )
                }
            })?;
        for key in ["popup", "activity"] {
            let Some(section) = widget.settings.get_mut(key) else {
                continue;
            };
            let Some(qml) = section["qml"].as_str() else {
                continue;
            };
            let origin = if overrides.get(key).and_then(|p| p.get("qml")).is_some() {
                self.path
            } else {
                &path
            };
            let component = origin.with_file_name(qml).components().collect::<PathBuf>();
            section["qml"] = assets::versioned_url(&component, files)
                .with_context(|| format!("{name}: missing {key} {}", component.display()))?
                .into();
        }
        Ok((path, widget))
    }

    fn settings(
        &self,
        name: &str,
        def: &Object,
        overrides: &Object,
        path: &Path,
        files: &mut Files,
    ) -> Result<Widget> {
        for k in def.keys().chain(overrides.keys()) {
            ensure!(
                Scope::Widget.allows(k)
                    || matches!(
                        k.as_str(),
                        "style"
                            | "source"
                            | "label"
                            | "icon"
                            | "active_icon"
                            | "fallback"
                            | "status"
                            | "action"
                            | "interval"
                            | "interactions"
                            | "slider"
                            | "selection"
                            | "activity"
                            | "display_device"
                            | "keyboard_device"
                            | "trackpad_speed"
                            | "format"
                            | "date_format"
                            | "week_start"
                            | "cities"
                            | "queue"
                    ),
                "{name}: unknown option '{k}'"
            );
        }
        ensure!(
            !overrides.contains_key("source"),
            "{name}: unknown option 'source'"
        );
        let mut appearance = self.layout.styles.widget(name, def, overrides)?;
        let popup = appearance.shift_remove("popup");
        let mut w = def.clone();
        w.extend(overrides.clone());
        w.extend(appearance);
        for key in [
            "popup",
            "activity",
            "slider",
            "selection",
            "interactions",
            "queue",
        ] {
            if let Some(value) = overrides.get(key) {
                let at = format!("{name}.{key}");
                let mut merged = section(def, key, &at)?.clone();
                merged.extend(mapping(value, &at)?.clone());
                w.insert(key.into(), merged.into());
            }
        }
        let source = controls::resolve(name, &mut w)?;
        if let Some(Value::Object(panel)) = w.get_mut("popup")
            && let Some(Value::Object(style)) = popup
        {
            panel.extend(style);
        }
        let choices = icons::resolve(name, [(overrides, self.path), (def, path)], files)?;
        if !choices.is_empty() {
            w.insert("icons".into(), choices.into());
        }
        Ok(Widget {
            id: name.into(),
            source,
            settings: w,
        })
    }

    fn describe(&self) -> Vec<Entry> {
        let mut names = self.layout.activities.clone();
        for dir in &self.directories {
            for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
                if let Some(filename) = entry.file_name().to_str()
                    && !filename.starts_with('.')
                    && let Some(id) = filename.strip_suffix(".yaml")
                {
                    names.insert(id.to_owned());
                }
            }
        }
        let placed = &self.layout.names;
        for id in placed {
            names.remove(id);
        }
        placed
            .iter()
            .chain(&names)
            .enumerate()
            .map(|(index, id)| {
                let definition = match self.resolve(id, &mut Files::new()) {
                    Ok((path, settings)) => Definition::Resolved { path, settings },
                    Err(e) => Definition::Invalid {
                        error: format!("{e:#}"),
                    },
                };
                Entry {
                    id: id.clone(),
                    placed: index < placed.len(),
                    activity: self.layout.activities.contains(id),
                    definition,
                }
            })
            .collect()
    }

    pub(crate) fn load(mut self, files: &mut Files) -> Result<Configuration> {
        let widgets = self
            .layout
            .names
            .iter()
            .map(|id| self.resolve(id, files).map(|(_, spec)| spec))
            .collect::<Result<Vec<_>>>()?;
        let mut auxiliary = vec![];
        let mut settings = section(&self.layout.styles.bar, "clock", "bar.clock")?.clone();
        let visible = settings.get("visible") != Some(&Value::Bool(false));
        settings.retain(|key, _| {
            !matches!(
                key.as_str(),
                "background" | "border_color" | "border_width" | "radius" | "visible"
            )
        });
        settings.insert("source".into(), "clock".into());
        let source = controls::resolve("bar.clock", &mut settings)?;
        if visible {
            // Only replace a clock that the layout added implicitly.
            if !self.layout.clock_placed && widgets.iter().any(|w| w.source == Source::Clock) {
                self.layout
                    .islands
                    .retain(|island| island["id"] != "bar.clock");
            } else {
                auxiliary.push(Widget {
                    id: "bar.clock".into(),
                    source,
                    settings,
                });
            }
        }

        // Only placed triggers need bindings. Opening a target never forwards its clicks.
        let targets = widgets
            .iter()
            .chain(&auxiliary)
            .filter_map(|w| w.settings["interactions"].as_object())
            .flat_map(Object::values)
            .filter_map(|binding| binding.as_str()?.strip_prefix("popup:"))
            .map(str::to_owned)
            .collect::<BTreeSet<_>>();
        // A bar button, a popup shortcut and an activity share one provider by ID.
        for id in targets.union(&self.layout.activities) {
            if !widgets.iter().chain(&auxiliary).any(|w| w.id == *id) {
                auxiliary.push(self.resolve(id, files)?.1);
            }
        }
        for widget in widgets.iter().chain(&auxiliary) {
            let id = &widget.id;
            if self.layout.activities.contains(id) {
                ensure!(
                    matches!(
                        widget.source,
                        Source::Media | Source::Timer | Source::Stopwatch
                    ) || widget.settings.contains_key("activity"),
                    "dynamic activity '{id}' needs media, timer, stopwatch or a custom activity definition"
                );
            }
            if targets.contains(id) {
                ensure!(widget.settings.contains_key("popup"), "{id} has no popup");
            }
        }
        ensure!(
            widgets
                .iter()
                .chain(&auxiliary)
                .filter(|w| w.source == Source::Audio)
                .count()
                <= 1,
            "only one audio control is supported"
        );
        let layout = self.layout;
        for island in &layout.islands {
            if let Some(ids) = island["dynamic"]["feedback"].as_array() {
                for id in ids {
                    ensure!(
                        widgets.iter().any(|w| w.id == *id
                            && matches!(
                                w.source,
                                Source::Audio | Source::Brightness | Source::NightLight
                            )),
                        "island {}: dynamic feedback {id} must reference a placed audio, brightness or night-light widget",
                        island["id"]
                    );
                }
            }
        }
        Ok(Configuration {
            theme: layout.styles.theme,
            bar: layout.styles.bar,
            islands: layout.islands,
            auxiliary,
            widgets,
            trackpad_speed: layout.trackpad_speed,
            reduced: layout
                .reduced
                .as_bool()
                .context("reduced_motion must be true or false")?,
        })
    }
}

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
        ensure!(
            !name.is_empty()
                && name.bytes().enumerate().all(|(i, b)| b.is_ascii_lowercase()
                    || b.is_ascii_digit()
                    || i > 0 && b == b'-'),
            "invalid widget ID '{name}'"
        );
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
        if let Some(panel) = widget.settings.get_mut("popup")
            && let Some(qml) = panel["qml"].as_str()
        {
            let origin = if overrides.get("popup").and_then(|p| p.get("qml")).is_some() {
                self.path
            } else {
                &path
            };
            let component = origin.with_file_name(qml).components().collect::<PathBuf>();
            panel["qml"] = assets::versioned_url(&component, files)
                .with_context(|| format!("{name}: missing popup {}", component.display()))?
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
                            | "display_device"
                            | "keyboard_device"
                            | "trackpad_speed"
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
        for key in ["popup", "slider", "selection", "interactions"] {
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
        let mut names = BTreeSet::new();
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
                    definition,
                }
            })
            .collect()
    }

    pub(crate) fn load(self, files: &mut Files) -> Result<Configuration> {
        let widgets = self
            .layout
            .names
            .iter()
            .map(|id| self.resolve(id, files).map(|(_, spec)| spec))
            .collect::<Result<Vec<_>>>()?;
        ensure!(
            widgets.iter().filter(|w| w.source == Source::Audio).count() <= 1,
            "only one audio control is supported"
        );
        let layout = self.layout;
        for island in &layout.islands {
            if let Some(ids) = island["dynamic"]["activities"].as_array() {
                for id in ids {
                    ensure!(
                        widgets
                            .iter()
                            .any(|w| w.id == *id && w.source == Source::Media),
                        "island {}: dynamic activity {id} must reference a placed media widget",
                        island["id"]
                    );
                }
            }
            if let Some(ids) = island["dynamic"]["feedback"].as_array() {
                for id in ids {
                    ensure!(
                        widgets.iter().any(|w| w.id == *id
                            && matches!(w.source, Source::Audio | Source::Brightness)),
                        "island {}: dynamic feedback {id} must reference a placed audio or brightness widget",
                        island["id"]
                    );
                }
            }
        }
        Ok(Configuration {
            theme: layout.styles.theme,
            bar: layout.styles.bar,
            islands: layout.islands,
            widgets,
            trackpad_speed: layout.trackpad_speed,
            reduced: layout
                .reduced
                .as_bool()
                .context("reduced_motion must be true or false")?,
        })
    }
}

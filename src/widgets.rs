use crate::{
    Files, Object, controls, icons, layout::Layout, mapping, read, section, styles::Scope,
};
use anyhow::{Context, Result, bail, ensure};
use serde_json::{Value, json};
use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
};

pub struct Catalog<'a> {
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

    fn resolve(&self, name: &str, files: &mut Files) -> Result<(PathBuf, Value)> {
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
        if let Some(qml) = widget["popup"]["qml"].as_str() {
            let origin = if overrides.get("popup").and_then(|p| p.get("qml")).is_some() {
                self.path
            } else {
                &path
            };
            let component = origin.with_file_name(qml).components().collect::<PathBuf>();
            files.insert(component.clone());
            ensure!(
                component.is_file(),
                "{name}: missing popup {}",
                component.display()
            );
            widget["popup"]["qml"] = format!(
                "{}?v={}",
                icons::file_url(&component),
                icons::modified(&component.metadata()?)
            )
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
    ) -> Result<Value> {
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
        w.insert("id".into(), name.into());
        for key in ["popup", "slider", "selection", "interactions"] {
            if let Some(value) = overrides.get(key) {
                let at = format!("{name}.{key}");
                let mut merged = section(def, key, &at)?.clone();
                merged.extend(mapping(value, &at)?.clone());
                w.insert(key.into(), merged.into());
            }
        }
        controls::resolve(name, &mut w)?;
        if let Some(Value::Object(panel)) = w.get_mut("popup")
            && let Some(Value::Object(style)) = popup
        {
            panel.extend(style);
        }
        let choices = icons::resolve(name, [(overrides, self.path), (def, path)], files)?;
        if !choices.is_empty() {
            w.insert("icons".into(), choices.into());
        }
        Ok(w.into())
    }

    pub fn describe(&self) -> Vec<Value> {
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
                let mut entry = json!({"id":id,"placed":index<placed.len()});
                match self.resolve(id, &mut Files::new()) {
                    Ok((path, spec)) => {
                        entry["path"] = json!(path);
                        entry["settings"] = spec;
                    }
                    Err(e) => entry["error"] = format!("{e:#}").into(),
                }
                entry
            })
            .collect()
    }

    fn load(&self, files: &mut Files) -> Result<Value> {
        let layout = &self.layout;
        let widgets = layout
            .names
            .iter()
            .map(|id| self.resolve(id, files).map(|(_, spec)| spec))
            .collect::<Result<Vec<_>>>()?;
        ensure!(
            widgets.iter().filter(|w| w["source"] == "audio").count() <= 1,
            "only one audio control is supported"
        );
        ensure!(
            layout.reduced.is_boolean(),
            "reduced_motion must be true or false"
        );
        Ok(
            json!({"theme":layout.styles.theme,"bar":layout.styles.bar,"islands":layout.islands,"widgets":widgets,"reduced":layout.reduced}),
        )
    }
}

pub fn snapshot(path: &Path, defaults: &Path) -> Value {
    let mut files = Files::from([path.to_owned()]);
    let mut result = json!({"path":path});
    match Catalog::open(path, defaults, &mut files).and_then(|catalog| catalog.load(&mut files)) {
        Ok(config) => result["config"] = config,
        Err(e) => result["error"] = format!("{e:#}").into(),
    }
    // FileView can watch a missing file only if its parent exists.
    let watch = files
        .into_iter()
        .map(|mut p| {
            while p.parent().is_some_and(|parent| !parent.exists()) && p.pop() {}
            p
        })
        .collect::<BTreeSet<_>>();
    result["watch"] = json!(watch);
    result
}

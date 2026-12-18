use super::{
    schema::LAYOUT,
    yaml::{self, Document, Lines},
};
use crate::{Files, Object, assets};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::path::{Path, PathBuf};

pub(super) fn local_path(value: &Value) -> Option<&str> {
    value
        .as_str()
        .filter(|s| !s.trim().is_empty() && !s.contains('\0') && !s.contains("://"))
}

pub(super) fn load(
    path: &Path,
    files: &mut Files,
    requested: Option<&str>,
) -> Result<(Document, Option<String>)> {
    let mut loader = Loader {
        files,
        active: Vec::new(),
        remaining: 256,
        requested,
        selected: None,
    };
    let mut layout = None;
    loader.apply(path, &mut layout)?;
    Ok((layout.context("missing layout")?, loader.selected))
}

struct Loader<'a> {
    files: &'a mut Files,
    requested: Option<&'a str>,
    selected: Option<String>,
    active: Vec<PathBuf>,
    remaining: usize,
}

impl Loader<'_> {
    fn apply(&mut self, path: &Path, layout: &mut Option<Document>) -> Result<()> {
        assets::watch_asset(path, self.files);
        let identity = path
            .canonicalize()
            .with_context(|| path.display().to_string())?;
        ensure!(
            identity.is_file(),
            "{} must be a regular file",
            path.display()
        );
        if self.active.contains(&identity) {
            bail!("import cycle at {}", path.display());
        }
        ensure!(
            self.active.len() < 32,
            "imports exceed 32 levels at {}",
            path.display()
        );
        ensure!(
            self.remaining > 0,
            "layout exceeds 256 files including repeated imports"
        );
        self.remaining -= 1;
        self.active.push(identity);
        let mut document = yaml::read(path)?;
        let profile = if self.active.len() == 1 {
            super::profiles::select(&mut document, self.requested)?
        } else {
            None
        };
        if let Some(imports) = document.fields.shift_remove("imports") {
            let at = document.lines.root().child("imports");
            let list = imports
                .as_array()
                .with_context(|| format!("{at}: imports must be a list of paths"))?;
            for (i, entry) in list.iter().enumerate() {
                let source = at.child(&i.to_string());
                let file = local_path(entry)
                    .with_context(|| format!("{source}: imports[{i}] needs a local file path"))?;
                let target = path.with_file_name(file).components().collect::<PathBuf>();
                self.apply(&target, layout)
                    .with_context(|| format!("{source}: imports[{i}]"))?;
            }
            document.lines.children.remove("imports");
        }
        let base = layout.get_or_insert_with(|| Document {
            fields: Object::new(),
            lines: document.lines.here(),
        });
        super::edits::apply(base, &mut document)?;
        LAYOUT.check(&document.fields, document.lines.root(), "")?;
        overlay(
            &mut base.fields,
            &mut base.lines,
            document.fields,
            document.lines,
        );
        if let Some(profile) = profile {
            if let Some(file) = profile.file {
                self.apply(&file, layout)
                    .with_context(|| format!("{}: profile '{}'", path.display(), profile.name))?;
            }
            self.selected = Some(profile.name);
        }
        self.active.pop();
        Ok(())
    }
}

// Keep the winning field and its source together, including inside partial
// overrides such as a popup whose width and QML come from different files.
pub(super) fn overlay(base: &mut Object, origins: &mut Lines, fields: Object, mut lines: Lines) {
    // Aliases and YAML merges have a location at the enclosing key.
    // Save it for inherited children before changing this mapping's origin.
    for key in base.keys() {
        if !origins.children.contains_key(key) {
            origins.children.insert(key.clone(), origins.here());
        }
    }
    for (key, value) in fields {
        let source = lines.take(&key);
        if let Some(previous) = base.get_mut(&key).and_then(Value::as_object_mut)
            && let Value::Object(next) = value
        {
            let mut old = origins.take(&key);
            overlay(previous, &mut old, next, source);
            origins.children.insert(key, old);
        } else {
            origins.children.insert(key.clone(), source);
            base.insert(key, value);
        }
    }
    origins.file = lines.file;
    origins.line = lines.line;
}

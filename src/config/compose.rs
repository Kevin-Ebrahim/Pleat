use super::{
    document::{self, Document},
    schema::LAYOUT,
};
use crate::{Files, assets};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::path::{Path, PathBuf};

pub(super) fn local_path(value: &Value) -> Option<&str> {
    value
        .as_str()
        .filter(|s| !s.trim().is_empty() && !s.contains('\0') && !s.contains("://"))
}

pub(super) type Resets = Vec<(Vec<String>, Value, super::Site)>;

pub(super) fn load(
    path: &Path,
    files: &mut Files,
    requested: Option<&str>,
) -> Result<(Document, Option<String>, Resets)> {
    let mut loader = Loader {
        files,
        active: Vec::new(),
        remaining: 256,
        requested,
        selected: None,
        resets: vec![],
    };
    let mut layout = Document::new(path);
    loader.apply(path, &mut layout)?;
    LAYOUT.check(&layout, "")?;
    Ok((layout, loader.selected, loader.resets))
}

struct Loader<'a> {
    files: &'a mut Files,
    requested: Option<&'a str>,
    selected: Option<String>,
    resets: Resets,
    active: Vec<PathBuf>,
    remaining: usize,
}

impl Loader<'_> {
    fn apply(&mut self, path: &Path, layout: &mut Document) -> Result<()> {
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
        let mut document = document::read(path)?;
        let profile = if self.active.len() == 1 {
            super::profiles::select(&mut document, self.requested)?
        } else {
            None
        };
        if let Some(imports) = document.take("imports") {
            let at = imports.root();
            let list = imports
                .value()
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
        }
        super::edits::apply(layout, &mut document, &mut self.resets)?;
        LAYOUT.fragment(&document, "")?;
        layout.overlay(document);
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

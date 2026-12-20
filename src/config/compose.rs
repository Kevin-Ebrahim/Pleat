use super::{
    FileContext,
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
    selected: &mut Option<String>,
) -> Result<(Document, Option<String>, Resets)> {
    let mut loader = Loader {
        files,
        active: Vec::new(),
        remaining: 256,
        requested,
        selected,
        resets: vec![],
    };
    let mut layout = Document::new(path);
    let profile = loader.apply(path, &mut layout)?;
    LAYOUT.check(&layout, "")?;
    Ok((layout, profile, loader.resets))
}

struct Loader<'a> {
    files: &'a mut Files,
    requested: Option<&'a str>,
    selected: &'a mut Option<String>,
    resets: Resets,
    active: Vec<PathBuf>,
    remaining: usize,
}

impl Loader<'_> {
    fn apply(&mut self, path: &Path, layout: &mut Document) -> Result<Option<String>> {
        assets::watch_asset(path, self.files);
        let identity = path
            .canonicalize()
            .map_err(|e| FileContext::read(path, e))?;
        ensure!(
            identity.is_file(),
            "{} must be a regular file",
            path.display()
        );
        if self.active.contains(&identity) {
            bail!(FileContext::At("import cycle", path.to_owned()));
        }
        ensure!(
            self.active.len() < 32,
            FileContext::At("imports exceed 32 levels", path.to_owned())
        );
        ensure!(
            self.remaining > 0,
            "layout exceeds 256 files including repeated imports"
        );
        self.remaining -= 1;
        self.active.push(identity);
        let mut document = document::read(path)?;
        let profile = if self.active.len() == 1 {
            let selection = super::profiles::select(&mut document, self.requested)?;
            // Remember even the implicit base for errors in later imports.
            // Only explicitly configured profiles belong in the runtime JSON.
            *self.selected = Some(
                selection
                    .as_ref()
                    .map_or("base", |p| p.name.as_str())
                    .to_owned(),
            );
            selection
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
                self.apply(&target, layout).map_err(|e| {
                    FileContext::new(
                        source.file,
                        format!(": line {}: imports[{i}]", source.line),
                        e,
                    )
                })?;
            }
        }
        super::edits::apply(layout, &mut document, &mut self.resets)?;
        LAYOUT.fragment(&document, "")?;
        layout.overlay(document);
        if let Some(profile) = &profile
            && let Some(file) = &profile.file
        {
            self.apply(file, layout)
                .map_err(|e| FileContext::new(path, format!(": profile '{}'", profile.name), e))?;
        }
        self.active.pop();
        Ok(profile.map(|p| p.name))
    }
}

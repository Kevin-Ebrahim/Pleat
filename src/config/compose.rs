use super::{
    document::{self, Document},
    schema::LAYOUT,
};
use crate::{Files, assets};
use anyhow::{Context, Result, bail, ensure};
use std::path::{Path, PathBuf};

pub(super) fn load(path: &Path, files: &mut Files) -> Result<Document> {
    let mut loader = Loader {
        files,
        active: Vec::new(),
        remaining: 256,
    };
    let mut layout = None;
    loader.apply(path, &mut layout)?;
    let document = layout.context("missing layout")?;
    LAYOUT.check(document.value(), document.root(), "")?;
    Ok(document)
}

struct Loader<'a> {
    files: &'a mut Files,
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
        let mut document = document::read(path)?;
        if let Some(imports) = document.take("imports") {
            let at = imports.root();
            let list = imports
                .value()
                .as_array()
                .with_context(|| format!("{at}: imports must be a list of paths"))?;
            for (i, entry) in list.iter().enumerate() {
                let source = at.child(&i.to_string());
                let file = entry
                    .as_str()
                    .filter(|s| !s.trim().is_empty() && !s.contains('\0') && !s.contains("://"))
                    .with_context(|| format!("{source}: imports[{i}] needs a local file path"))?;
                let target = path.with_file_name(file).components().collect::<PathBuf>();
                self.apply(&target, layout)
                    .with_context(|| format!("{source}: imports[{i}]"))?;
            }
        }
        self.active.pop();
        let base = layout.get_or_insert_with(|| document.empty());
        super::edits::apply(base, &mut document)?;
        LAYOUT.fragment(&document)?;
        base.overlay(document);
        Ok(())
    }
}

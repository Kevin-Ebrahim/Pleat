// Flat files and package folders share a namespace and the same widget schema.
use crate::{Files, Object, assets, config::Field};
use anyhow::{Context, Result, bail, ensure};
use rustix::fs::{Access, access};
use serde_json::Value;
use std::{collections::BTreeSet, fs, path::PathBuf};

const MANIFEST: &str = "widget.yaml";

pub(super) struct DefinitionFile {
    pub path: PathBuf,
    packaged: bool,
}

impl DefinitionFile {
    pub fn find(dirs: &[PathBuf], id: &str, files: &mut Files) -> Result<Self> {
        ensure!(super::valid_widget_id(id), "invalid widget ID '{id}'");
        for dir in dirs {
            let flat = dir.join(format!("{id}.yaml"));
            let manifest = dir.join(id).join(MANIFEST);
            // Watch both candidates so adding or removing a local definition
            // also rechecks the choice of definition on the running bar.
            assets::watch_asset(&flat, files);
            assets::watch_asset(&manifest, files);
            match (flat.is_file(), manifest.is_file()) {
                (true, true) => bail!(
                    "ambiguous widget '{id}': both {} and {} exist",
                    flat.display(),
                    manifest.display()
                ),
                (true, false) => {
                    return Ok(Self {
                        path: flat,
                        packaged: false,
                    });
                }
                (false, true) => {
                    return Ok(Self {
                        path: manifest,
                        packaged: true,
                    });
                }
                _ => {}
            }
        }
        bail!("{id}: no definition at widgets/{id}.yaml or widgets/{id}/{MANIFEST}")
    }

    pub fn discover(dirs: &[PathBuf], ids: &mut BTreeSet<String>) {
        for dir in dirs {
            for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
                let filename = entry.file_name();
                let Some(name) = filename.to_str().filter(|n| !n.starts_with('.')) else {
                    continue;
                };
                if let Some(id) = name.strip_suffix(".yaml") {
                    ids.insert(id.to_owned());
                } else if entry.path().join(MANIFEST).is_file() {
                    ids.insert(name.to_owned());
                }
            }
        }
    }

    // Resolve only the program of a command supplied by the package. Arguments
    // and commands supplied by a layout override belong to the user.
    pub fn resolve_commands(
        &self,
        settings: &mut Object,
        origin: &Field,
        files: &mut Files,
    ) -> Result<()> {
        if !self.packaged {
            return Ok(());
        }
        for key in ["status", "action", "slider", "selection"] {
            let Some(value) = settings.get_mut(key) else {
                continue;
            };
            let field = origin.child(key);
            let (args, field) = if matches!(key, "slider" | "selection") {
                let Some(set) = value.get_mut("set") else {
                    continue;
                };
                (set, field.child("set"))
            } else {
                (value, field)
            };
            if field.location.file != self.path {
                continue;
            }
            let Some(Value::String(program)) = args.get_mut(0) else {
                continue;
            };
            if !program.starts_with("./") {
                continue;
            }
            let path = self
                .path
                .with_file_name(&*program)
                .components()
                .collect::<PathBuf>();
            assets::watch_asset(&path, files);
            ensure!(
                path.is_file() && access(&path, Access::EXEC_OK).is_ok(),
                "{field}: expected an executable at {}",
                path.display()
            );
            *program = path
                .to_str()
                .context("package command path must be UTF-8")?
                .to_owned();
        }
        Ok(())
    }
}

use super::*;
use rustix::fs::{Access, access};
use std::path::Component;

#[derive(Clone, Copy)]
pub(super) enum Kind {
    Popup,
    Activity,
    Helper,
}

pub(super) const COMPONENTS: [(&str, Kind); 2] =
    [("popup", Kind::Popup), ("activity", Kind::Activity)];

// During package validation a manifest lives in staging but its relative
// paths start at the published directory. Layout overrides start at the
// file which supplied them. Both see the same proposed package contents.
pub(super) struct WidgetFiles<'a> {
    pub watched: &'a mut Files,
    pub library: &'a Library,
    pub instance: &'a str,
    pub definition: &'a str,
    pub references: &'a mut Vec<Reference>,
}

struct Asset {
    path: PathBuf,
    disk: PathBuf,
    dependency: Option<Reference>,
}

impl WidgetFiles<'_> {
    pub fn required(
        &mut self,
        field: &Field,
        relative: &str,
        kind: Kind,
    ) -> Result<(PathBuf, String)> {
        let mut asset = self.locate(field, relative)?;
        self.references.extend(asset.dependency.take());
        self.validate(field, kind, asset)
    }

    fn validate(&mut self, field: &Field, kind: Kind, asset: Asset) -> Result<(PathBuf, String)> {
        let version = assets::versioned_url_at(&asset.path, &asset.disk, self.watched)
            .filter(|_| {
                !matches!(kind, Kind::Helper) || access(&asset.disk, Access::EXEC_OK).is_ok()
            })
            .ok_or_else(|| AssetError {
                site: field.site(),
                reason: match kind {
                    Kind::Popup => "missing popup",
                    Kind::Activity => "missing activity",
                    Kind::Helper => "expected an executable at",
                },
                path: asset.disk,
            })?;
        Ok((asset.path, version))
    }

    // A settings or schema error can prevent construction from reaching
    // these bindings. Inspect only the remaining cross-package references.
    pub fn saved_assets(
        &mut self,
        loaded: Option<(DefinitionFile, Document)>,
        overrides: Document,
    ) -> Vec<anyhow::Error> {
        let (file, merged) = match loaded {
            Some((file, mut doc)) => {
                doc.apply_overrides(overrides);
                (Some(file), doc)
            }
            None => (None, overrides),
        };
        let origin = match &file {
            Some(file) => merged.root().at(self.instance).widget(&file.path),
            None => merged.root().at(format!("widgets.{}", self.instance)),
        };
        let mut errors = Vec::new();
        let mut check = |field: Field, path: &str, kind| {
            let Ok(mut asset) = self.locate(&field, path) else {
                return;
            };
            if let Some(binding) = asset.dependency.take()
                && !self.references.iter().any(|r| r.site == binding.site)
            {
                self.references.push(binding);
                if let Err(error) = self.validate(&field, kind, asset) {
                    errors.push(error);
                }
            }
        };
        for (key, kind) in COMPONENTS {
            if let Some(path) = merged.value().get(key).and_then(|v| v["qml"].as_str()) {
                check(origin.child(key).child("qml"), path, kind);
            }
        }
        if let Some(file) = &file {
            for (key, setter) in package::COMMANDS {
                let Some(value) = merged.value().get(key) else {
                    continue;
                };
                let field = origin.child(key);
                let (args, field) = if setter {
                    (&value["set"], field.child("set"))
                } else {
                    (value, field)
                };
                if let Some(program) = args[0].as_str()
                    && file.is_helper(&field, program)
                {
                    check(field, program, Kind::Helper);
                }
            }
        }
        errors
    }

    fn locate(&self, field: &Field, relative: &str) -> Result<Asset> {
        let file = &field.location.file;
        let Library::Directories {
            roots,
            change: Some((id, operation)),
        } = self.library
        else {
            let path: PathBuf = file.with_file_name(relative).components().collect();
            return Ok(Asset {
                disk: path.clone(),
                dependency: None,
                path,
            });
        };
        let target = roots[0].join(id);
        let staged = match operation {
            WidgetChange::Install(dir) | WidgetChange::Update(dir) => dir,
            WidgetChange::Remove => &target,
        };
        let origin = file
            .strip_prefix(staged)
            .map(|rest| target.join(rest))
            .unwrap_or_else(|_| file.to_path_buf());
        let path: PathBuf = origin.with_file_name(relative).components().collect();
        let destination = resolve(&target, None)?;
        let resolved = resolve(&path, Some((&destination, staged)))?;
        let mut dependency = None;
        let disk = if let Ok(rest) = resolved.strip_prefix(&destination) {
            if self.definition != id {
                dependency = Some(Reference {
                    instance: self.instance.to_owned(),
                    definition: id.clone(),
                    kind: ReferenceKind::Asset {
                        path: rest.to_owned(),
                    },
                    site: field.site(),
                });
            }
            staged.join(rest)
        } else {
            resolved
        };
        Ok(Asset {
            path,
            disk,
            dependency,
        })
    }
}

// Follow links before interpreting "..". The destination may not exist yet,
// and copied packages contain no symlinks. Never follow an old installed
// child in place of a file absent from the proposed tree.
fn resolve(path: &Path, overlay: Option<(&Path, &Path)>) -> Result<PathBuf> {
    let mut current = PathBuf::new();
    let mut pending: Vec<_> = std::path::absolute(path)?
        .components()
        .rev()
        .map(|part| part.as_os_str().to_owned())
        .collect();
    let mut links = 0;
    while let Some(part) = pending.pop() {
        if part == ".." {
            let disk = overlay
                .and_then(|(root, staged)| {
                    current
                        .strip_prefix(root)
                        .ok()
                        .map(|rest| staged.join(rest))
                })
                .unwrap_or_else(|| current.clone());
            ensure!(
                disk.is_dir(),
                "invalid parent in asset path {}",
                path.display()
            );
            current.pop();
            continue;
        }
        current.push(part);
        if overlay.is_some_and(|(root, _)| current.starts_with(root)) {
            continue;
        }
        if let Ok(link) = current.read_link() {
            links += 1;
            ensure!(links <= 40, "too many symbolic links in {}", path.display());
            current.pop();
            pending.extend(
                link.components()
                    .rev()
                    .map(Component::as_os_str)
                    .map(ToOwned::to_owned),
            );
        }
    }
    Ok(current)
}

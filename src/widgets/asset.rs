use super::*;
use std::path::Component;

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

pub(super) struct Asset {
    pub path: PathBuf,
    pub disk: PathBuf,
}

impl WidgetFiles<'_> {
    pub fn locate(&mut self, field: &Field, relative: &str) -> Result<Asset> {
        let file = &field.location.file;
        let Library::Directories {
            roots,
            change: Some((id, operation)),
        } = self.library
        else {
            let path: PathBuf = file.with_file_name(relative).components().collect();
            return Ok(Asset {
                disk: path.clone(),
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
        let disk = if let Ok(rest) = resolved.strip_prefix(&destination) {
            if self.definition != id {
                self.references.push(Reference {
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
        Ok(Asset { path, disk })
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

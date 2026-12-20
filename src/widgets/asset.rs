use super::*;
use rustix::fs::{Access, access};

#[derive(Clone, Copy)]
pub(super) enum Kind {
    Popup,
    Activity,
    Helper,
}

pub(super) const COMPONENTS: [(&str, Kind); 2] =
    [("popup", Kind::Popup), ("activity", Kind::Activity)];

type ResolvedAsset = (PathBuf, String);

pub(super) struct WidgetFiles<'a> {
    pub watched: &'a mut Files,
    pub instance: &'a str,
    pub definition: &'a str,
    packages: Option<&'a files::PackageFiles>,
    pub references: Vec<Reference>,
    pub declared: Option<BTreeMap<PathBuf, bool>>,
    bindings: Vec<(Site, Result<ResolvedAsset>)>,
}

impl<'a> WidgetFiles<'a> {
    pub fn new(
        watched: &'a mut Files,
        library: &'a Library,
        instance: &'a str,
        definition: &'a str,
    ) -> Self {
        Self {
            watched,
            packages: library.packages(),
            instance,
            definition,
            references: vec![],
            declared: matches!(library, Library::Single { .. }).then(BTreeMap::new),
            bindings: vec![],
        }
    }

    // Bind all package dependencies to the effective document, before any
    // error in settings, commands or styles can stop provider construction.
    pub fn bind(&mut self, file: Option<&DefinitionFile>, merged: &Document) {
        if self.packages.is_none() {
            return;
        }
        let origin = match file {
            Some(file) => merged.root().at(self.instance).widget(&file.path),
            None => merged.root().at(format!("widgets.{}", self.instance)),
        };
        let mut check = |field: Field, path: &str, kind| {
            let result = self.resolve(&field, path, kind);
            self.bindings.push((field.site(), result));
        };
        for (key, kind) in COMPONENTS {
            if let Some(path) = merged.value().get(key).and_then(|v| v["qml"].as_str()) {
                check(origin.child(key).child("qml"), path, kind);
            }
        }
        if let Some(file) = file {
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
    }

    pub fn required(&mut self, field: &Field, relative: &str, kind: Kind) -> Result<ResolvedAsset> {
        if !self.bindings.is_empty() {
            let requested = field.site();
            if let Some(index) = self
                .bindings
                .iter()
                .position(|(site, _)| *site == requested)
            {
                return self.bindings.remove(index).1;
            }
        }
        self.resolve(field, relative, kind)
    }

    pub fn remaining_errors(self) -> Vec<anyhow::Error> {
        self.bindings
            .into_iter()
            .filter_map(|(_, result)| result.err())
            .collect()
    }

    fn resolve(&mut self, field: &Field, relative: &str, kind: Kind) -> Result<ResolvedAsset> {
        let file = field.location.file;
        let origin = self
            .packages
            .map_or_else(|| file.to_owned(), |tree| tree.published(file));
        let path: PathBuf = origin.with_file_name(relative).components().collect();
        let (disk, affected_by) = if let Some(tree) = self.packages {
            let lookup = tree.lookup(&path);
            for (id, part) in lookup.packages {
                if id != self.definition {
                    self.references.push(Reference {
                        instance: self.instance.to_owned(),
                        definition: id,
                        kind: ReferenceKind::Asset { path: part },
                        site: field.site(),
                    });
                }
            }
            (lookup.disk.ok(), lookup.affected_by)
        } else {
            (Some(path.clone()), None)
        };
        let version = disk
            .as_ref()
            .and_then(|file| {
                assets::versioned_url_at(&path, file, self.watched).filter(|_| {
                    !matches!(kind, Kind::Helper) || access(file, Access::EXEC_OK).is_ok()
                })
            })
            .ok_or_else(|| AssetError {
                site: field.site(),
                reason: match kind {
                    Kind::Popup => "missing popup",
                    Kind::Activity => "missing activity",
                    Kind::Helper => "expected an executable at",
                },
                path: disk.unwrap_or_else(|| path.clone()),
                affected_by,
            })?;
        if let Some(files) = &mut self.declared {
            files.insert(path.clone(), true);
        }
        Ok((path, version))
    }
}

// Package inspection needs two facts from a path: where to read it, and
// which package directories must exist for the lookup to keep working.
use super::{WidgetChange, valid_widget_id};
use std::{
    collections::BTreeMap,
    fs, io,
    path::{Component, Path, PathBuf},
};

pub(super) struct PackageFiles {
    root: PathBuf,
    existing: PathBuf,
    replacement: Option<Replacement>,
}

struct Replacement {
    id: String,
    published: PathBuf,
    target: PathBuf,
    stage: PathBuf,
}

pub(super) struct Lookup {
    pub disk: io::Result<PathBuf>,
    pub affected_by: Option<String>,
    pub packages: BTreeMap<String, PathBuf>,
}

impl PackageFiles {
    pub fn new(dir: &Path, change: Option<&(&str, WidgetChange)>) -> io::Result<Self> {
        // A preview before init must leave the user's directory tree alone.
        let dir = std::path::absolute(dir)?;
        let mut ancestor = dir.as_path();
        while !ancestor.try_exists()? {
            ancestor = ancestor.parent().ok_or(io::ErrorKind::NotFound)?;
        }
        let existing = ancestor.canonicalize()?;
        let root = existing.join(dir.strip_prefix(ancestor).unwrap());
        let replacement = match change {
            Some((id, WidgetChange::Update(stage) | WidgetChange::Install(stage))) => {
                Some(Replacement {
                    id: (*id).to_owned(),
                    published: dir.join(id),
                    target: root.join(id),
                    stage: stage.clone(),
                })
            }
            _ => None,
        };
        Ok(Self {
            root,
            existing,
            replacement,
        })
    }

    pub fn candidate(&self, id: &str) -> Option<&Path> {
        self.replacement
            .as_ref()
            .filter(|r| r.id == id)
            .map(|r| r.stage.as_path())
    }

    pub fn published(&self, file: &Path) -> PathBuf {
        if let Some(r) = &self.replacement
            && let Ok(relative) = file.strip_prefix(&r.stage)
        {
            return r.published.join(relative);
        }
        file.to_owned()
    }

    pub fn lookup(&self, path: &Path) -> Lookup {
        let mut trace = Trace {
            files: self,
            current: PathBuf::new(),
            packages: BTreeMap::new(),
            links: 0,
            substituted: false,
        };
        let result = std::path::absolute(path).and_then(|path| trace.visit(&path));
        // The trace discovers dependencies. Use the unmodified OS lookup
        // unless part of the path actually crossed the proposed tree.
        let disk = if !trace.substituted {
            Ok(path.to_owned())
        } else {
            result.and_then(|_| {
                // A replacement may supply a missing file or change its
                // type. It cannot repair an invalid published path, e.g.
                // one that only fits the OS limit after collapsing "..".
                if let Err(error) = path.metadata()
                    && !matches!(
                        error.kind(),
                        io::ErrorKind::NotFound | io::ErrorKind::NotADirectory
                    )
                {
                    return Err(error);
                }
                Ok(trace.disk())
            })
        };
        // A directory crossed in transit blocks removal. Once traversal
        // succeeds, an external endpoint is independent of this update.
        let affected_by = self
            .replacement
            .as_ref()
            .filter(|r| {
                trace.packages.contains_key(&r.id)
                    && (disk.is_err() || trace.current.starts_with(&r.target))
            })
            .map(|r| r.id.clone());
        Lookup {
            disk,
            affected_by,
            packages: trace.packages,
        }
    }
}

struct Trace<'a> {
    files: &'a PackageFiles,
    current: PathBuf,
    packages: BTreeMap<String, PathBuf>,
    links: u8,
    substituted: bool,
}

impl Trace<'_> {
    fn staged(&self) -> Option<PathBuf> {
        let r = self.files.replacement.as_ref()?;
        Some(r.stage.join(self.current.strip_prefix(&r.target).ok()?))
    }

    fn disk(&self) -> PathBuf {
        self.staged().unwrap_or_else(|| self.current.clone())
    }

    fn created_parent(&self) -> bool {
        self.current != self.files.existing
            && self.current.starts_with(&self.files.existing)
            && self.files.root.starts_with(&self.current)
            && self.files.replacement.is_some()
    }

    fn visit(&mut self, path: &Path) -> io::Result<()> {
        for part in path.components() {
            match part {
                Component::ParentDir => {
                    // Ask the kernel to traverse "..". stat(dir) alone
                    // succeeds even without directory search permission.
                    if !self.created_parent() {
                        self.disk().join("..").metadata()?;
                    }
                    self.current.pop();
                }
                Component::Normal(name) => {
                    self.current.push(name);
                    if self.created_parent() {
                        self.substituted = true;
                        continue;
                    }
                    // Record entry before any fallible lookup. Leaving via
                    // ".." cannot undo the dependency on this directory.
                    if let Ok(rel) = self.current.strip_prefix(&self.files.root) {
                        let mut parts = rel.iter();
                        if let Some(id) = parts
                            .next()
                            .and_then(|s| s.to_str())
                            .filter(|id| valid_widget_id(id))
                        {
                            self.packages
                                .insert(id.to_owned(), parts.as_path().to_owned());
                        }
                    }
                    if self
                        .files
                        .replacement
                        .as_ref()
                        .is_some_and(|r| self.current.starts_with(&r.target))
                    {
                        // Copied packages cannot contain symbolic links.
                        self.substituted = true;
                    } else if let Ok(link) = self.current.read_link() {
                        self.links += 1;
                        if self.links > 40 {
                            return Err(io::Error::other("too many symbolic links"));
                        }
                        self.current.pop();
                        self.visit(&link)?;
                    }
                }
                _ => self.current.push(part.as_os_str()),
            }
        }
        // components() drops a final slash or "/." in a symlink target.
        // Both require the preceding component to be a searchable directory.
        let raw = path.as_os_str().as_encoded_bytes();
        if (raw.ends_with(b"/") || raw.ends_with(b"/.")) && !self.created_parent() {
            self.disk().join(".").metadata()?;
        }
        Ok(())
    }
}

pub(super) fn same_input(before: &Path, after: &Path) -> bool {
    before.is_file()
        && after.is_file()
        && (before == after
            || matches!((fs::read(before), fs::read(after)), (Ok(a), Ok(b)) if a == b))
}

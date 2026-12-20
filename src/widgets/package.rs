// Flat files and package folders share a namespace and the same widget schema.
use crate::{
    Files, Object, assets,
    config::{Field, schema::settings::Values},
};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::{
    collections::BTreeSet,
    fs,
    path::{Path, PathBuf},
};

pub(super) const COMMANDS: [(&str, bool); 5] = [
    ("status", false),
    ("action", false),
    ("slider", true),
    ("selection", true),
    ("monitor", false),
];

const MANIFEST: &str = "widget.yaml";

#[derive(Debug)]
pub(super) struct AmbiguousDefinition {
    id: String,
    flat: PathBuf,
    manifest: PathBuf,
}

impl AmbiguousDefinition {
    pub(super) fn render(&self, path: impl Fn(&Path) -> String) -> String {
        format!(
            "ambiguous widget '{}': both {} and {} exist. Rename or remove one.",
            self.id,
            path(&self.flat),
            path(&self.manifest)
        )
    }
}

impl std::fmt::Display for AmbiguousDefinition {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.render(|p| p.display().to_string()))
    }
}

impl std::error::Error for AmbiguousDefinition {}

#[derive(Debug)]
pub(super) struct MissingDefinition {
    pub id: String,
    pub suggestion: Option<super::WidgetSuggestion>,
}

impl std::fmt::Display for MissingDefinition {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        let id = &self.id;
        write!(f, "Unknown definition '{id}'.")?;
        if let Some(suggestion) = &self.suggestion {
            write!(f, " Did you mean '{}'?", suggestion.name())?;
        }
        write!(
            f,
            " See `pleat widgets`: {id}: no definition at widgets/{id}.yaml or widgets/{id}/{MANIFEST}"
        )
    }
}

impl std::error::Error for MissingDefinition {}

#[derive(Clone)]
pub(super) struct DefinitionFile {
    pub path: PathBuf,
    pub(super) packaged: bool,
}

impl DefinitionFile {
    // Manually installed definitions can be symlinks. Check the opened
    // target before reading, even when discovery already saw a regular file.
    pub(super) fn read(&self) -> Result<crate::config::Document> {
        use rustix::fs::{Mode, OFlags, open};
        let flags = OFlags::RDONLY | OFlags::CLOEXEC | OFlags::NONBLOCK;
        let source = (|| -> std::io::Result<String> {
            let file = fs::File::from(open(&self.path, flags, Mode::empty())?);
            if !file.metadata()?.is_file() {
                return Err(std::io::Error::other(
                    "expected a regular widget definition",
                ));
            }
            std::io::read_to_string(file)
        })()
        .map_err(|error| crate::config::FileContext::read(&self.path, error))?;
        crate::config::decode(&self.path, &source)
    }

    pub fn standalone(input: &Path, files: &mut Files) -> Result<(String, Self)> {
        // In a widget library, widgets/widget.yaml is the flat widget "widget".
        // Pass the directory explicitly for a package named "widgets".
        let manifest = input.file_name().is_some_and(|n| n == MANIFEST)
            && !input.parent().is_some_and(|p| p.ends_with("widgets"))
            && !input.is_dir();
        let (name, path, packaged) = if manifest {
            (
                input.parent().and_then(Path::file_name),
                input.to_owned(),
                true,
            )
        } else if input.extension().is_some_and(|s| s == "yaml") && !input.is_dir() {
            (input.file_stem(), input.to_owned(), false)
        } else {
            (input.file_name(), input.join(MANIFEST), true)
        };
        let id = name
            .and_then(|s| s.to_str())
            .filter(|s| super::valid_widget_id(s))
            .with_context(|| {
                format!("{}: expected a widget folder or <id>.yaml", input.display())
            })?;
        if packaged && let Some(parent) = path.parent().and_then(Path::parent) {
            files.insert(parent.to_owned());
        }
        assets::watch_asset(&path, files);
        Ok((id.to_owned(), Self { path, packaged }))
    }

    pub fn find(dirs: &[PathBuf], id: &str, files: &mut Files) -> Result<Self> {
        ensure!(super::valid_widget_id(id), "invalid widget ID '{id}'");
        for dir in dirs {
            let flat = dir.join(format!("{id}.yaml"));
            let manifest = dir.join(id).join(MANIFEST);
            // Moving a whole package changes the directory entry, not its manifest.
            files.insert(dir.clone());
            assets::watch_asset(&flat, files);
            assets::watch_asset(&manifest, files);
            match (flat.is_file(), manifest.is_file()) {
                (true, true) => bail!(AmbiguousDefinition {
                    id: id.into(),
                    flat,
                    manifest
                }),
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
        Err(MissingDefinition {
            id: id.to_owned(),
            suggestion: None,
        }
        .into())
    }

    pub fn discover(dirs: &[PathBuf]) -> BTreeSet<String> {
        Self::inventory(dirs, |_, _| {})
    }

    pub fn inventory(dirs: &[PathBuf], mut linked: impl FnMut(&str, PathBuf)) -> BTreeSet<String> {
        let mut ids = BTreeSet::new();
        for dir in dirs {
            for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
                let filename = entry.file_name();
                let Some(name) = filename.to_str().filter(|n| !n.starts_with('.')) else {
                    continue;
                };
                // A dangling link is a broken catalogue entry. Lookup reports why.
                if let Some(id) = name.strip_suffix(".yaml") {
                    ids.insert(id.to_owned());
                    if super::valid_widget_id(id) && entry.path().is_symlink() {
                        linked(id, entry.path());
                    }
                } else {
                    let manifest = entry.path().join(MANIFEST);
                    if manifest.is_file() {
                        ids.insert(name.to_owned());
                    }
                    if super::valid_widget_id(name)
                        && (entry.path().is_symlink() || manifest.is_symlink())
                    {
                        linked(name, manifest);
                    }
                }
            }
        }
        ids
    }

    // Catalogue entries include invalid IDs and ambiguous packages so users
    // can diagnose them. Suggestions must resolve to a single file.
    pub fn candidates(dirs: &[PathBuf]) -> BTreeSet<String> {
        Self::discover(dirs)
            .into_iter()
            .filter(|id| Self::find(dirs, id, &mut Files::new()).is_ok())
            .collect()
    }

    pub(super) fn is_helper(&self, field: &Field, program: &str) -> bool {
        self.packaged && field.location.file == self.path && program.starts_with("./")
    }

    // Expand settings in argv before Quickshell compares provider identities.
    // Only the package itself can opt into package-relative executables.
    pub fn resolve_commands(
        &self,
        settings: &mut Object,
        origin: &Field,
        values: &Values,
        files: &mut super::asset::WidgetFiles,
    ) -> Result<()> {
        let mut helpers = Object::new();
        for (key, setter) in COMMANDS {
            let Some(value) = settings.get_mut(key) else {
                continue;
            };
            let field = origin.child(key);
            let (args, field) = if setter {
                let Some(set) = value.get_mut("set") else {
                    continue;
                };
                (set, field.child("set"))
            } else {
                (value, field)
            };
            let Some(args) = args.as_array_mut() else {
                continue;
            };
            expand(args, &field, values, setter)?;
            let Some(Value::String(program)) = args.first_mut() else {
                continue;
            };
            if !self.is_helper(&field, program) {
                continue;
            }
            let (path, version) = files.required(&field, program, super::asset::Kind::Helper)?;
            // Replacing a helper changes the command's behaviour even if argv
            // stays identical. Keep the version out of the actual executable path.
            helpers.insert(key.into(), version.into());
            *program = path
                .to_str()
                .context("package command path must be UTF-8")?
                .to_owned();
        }
        if !helpers.is_empty() {
            settings.insert("helper_versions".into(), helpers.into());
        }
        Ok(())
    }
}

// Substitute whole arguments once. Never split text, reparse a replacement
// or turn a setting into a slider/selection placeholder.
fn expand(args: &mut [Value], field: &Field, values: &Values, setter: bool) -> Result<()> {
    for (i, arg) in args.iter_mut().enumerate() {
        let Some(key) = arg
            .as_str()
            .and_then(|s| s.strip_prefix("{settings."))
            .and_then(|s| s.strip_suffix('}'))
            .filter(|key| !key.contains(['{', '}']))
        else {
            continue;
        };
        let at = field.index(i);
        ensure!(i != 0, at.error("a setting cannot select the executable"));
        let value = values
            .data()
            .get(key)
            .with_context(|| at.error(format!("unknown widget setting '{key}'")))?;
        let text = match value {
            Value::String(s) => s.clone(),
            _ => value.to_string(),
        };
        let invalid = |message| values.command_error(key, message).related(field.index(i));
        ensure!(
            !text.is_empty(),
            invalid("would produce an empty command argument")
        );
        ensure!(!text.contains('\0'), invalid("contains a null character"));
        ensure!(
            !setter || text != "{value}",
            invalid("conflicts with the {value} placeholder")
        );
        *arg = Value::String(text);
    }
    Ok(())
}

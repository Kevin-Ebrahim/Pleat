use super::{
    Operation,
    source::Source,
    tree::{self, RECEIPT},
};
use crate::launcher::Installation;
use anyhow::{Context, Result, ensure};
use pleat::{Outcome, WidgetChange, valid_widget_id, validate_widget_change, widget_snapshot};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use serde::{Deserialize, Serialize};
use std::{fs, path::Path, process::ExitCode};

#[derive(Serialize, Deserialize, Debug, PartialEq)]
struct Receipt {
    id: String,
    #[serde(flatten)]
    origin: Source,
    digest: String,
}

impl Receipt {
    fn read(target: &Path, id: &str) -> Result<Self> {
        let path = target.join(RECEIPT);
        ensure!(
            !target.is_symlink() && !path.is_symlink() && path.is_file(),
            "{} is not a managed widget",
            target.display()
        );
        let info: Self = serde_json::from_slice(&fs::read(&path)?)
            .with_context(|| format!("invalid receipt at {}", path.display()))?;
        ensure!(info.id == id, "wrong widget receipt at {}", path.display());
        Ok(info)
    }

    fn check(&self, target: &Path) -> Result<()> {
        ensure!(
            tree::digest(target)? == self.digest,
            "{} has local changes. Save them elsewhere and restore the installed files first",
            target.display()
        );
        Ok(())
    }
}

fn list(dir: &Path, json: bool) -> Result<()> {
    #[derive(Serialize)]
    struct Installed {
        #[serde(flatten)]
        receipt: Receipt,
        modified: bool,
    }
    let mut rows = Vec::new();
    if dir.try_exists()? {
        for entry in fs::read_dir(dir)? {
            let entry = entry?;
            let path = entry.path();
            let Some(id) = path
                .file_name()
                .and_then(|s| s.to_str())
                .filter(|s| valid_widget_id(s))
            else {
                continue;
            };
            if entry.file_type()?.is_dir() && path.join(RECEIPT).try_exists()? {
                let receipt = Receipt::read(&path, id)?;
                rows.push(Installed {
                    modified: receipt.check(&path).is_err(),
                    receipt,
                });
            }
        }
    }
    rows.sort_by(|a, b| a.receipt.id.cmp(&b.receipt.id));
    if json {
        println!("{}", serde_json::to_string(&rows)?);
    } else if rows.is_empty() {
        println!("No managed widgets in {}", dir.display());
    } else {
        for row in rows {
            let origin = row.receipt.origin;
            print!("{:<20} {}", row.receipt.id, origin.source.escape_debug());
            if let Some(reference) = origin.reference {
                print!(" ({})", reference.escape_debug());
            }
            if let Some(revision) = origin.revision {
                print!("  {}", revision.escape_debug());
            }
            if row.modified {
                print!("  modified");
            }
            println!();
        }
    }
    Ok(())
}

struct Change<'a> {
    id: &'a str,
    layout: &'a Path,
    dry_run: bool,
}

pub(super) fn run(operation: Operation, layout: &Path, json: bool) -> Result<ExitCode> {
    ensure!(
        layout.file_name().is_some() && !layout.is_dir(),
        "expected a layout file path"
    );
    let dir = layout.with_file_name("widgets");
    match operation {
        Operation::List => list(&dir, json)?,
        Operation::Install {
            source,
            id,
            reference,
            dry_run,
        } => {
            let origin = Source::new(source, reference)?;
            let id = id.unwrap_or_else(|| origin.default_id().to_owned());
            Change {
                id: &id,
                layout,
                dry_run,
            }
            .apply(&dir, None, Some(origin))?;
        }
        Operation::Update {
            id,
            reference,
            dry_run,
        } => {
            let change = Change {
                id: &id,
                layout,
                dry_run,
            };
            let previous = change.existing(&dir)?;
            let mut origin = previous.origin.clone();
            if reference.is_some() {
                origin.reference = reference;
            }
            change.apply(&dir, Some(previous), Some(origin))?;
        }
        Operation::Remove { id, dry_run } => {
            let change = Change {
                id: &id,
                layout,
                dry_run,
            };
            let previous = change.existing(&dir)?;
            change.apply(&dir, Some(previous), None)?;
        }
        _ => unreachable!(),
    }
    Ok(ExitCode::SUCCESS)
}

impl Change<'_> {
    fn existing(&self, dir: &Path) -> Result<Receipt> {
        ensure!(valid_widget_id(self.id), "invalid widget ID");
        let target = dir.join(self.id);
        let previous = Receipt::read(&target, self.id)?;
        previous.check(&target)?;
        Ok(previous)
    }

    fn apply(&self, dir: &Path, old: Option<Receipt>, origin: Option<Source>) -> Result<()> {
        let Self {
            id,
            layout,
            dry_run,
        } = *self;
        ensure!(
            valid_widget_id(id),
            "invalid widget ID. Use lowercase letters, digits and hyphens"
        );
        let defaults = Installation::locate()?.defaults;
        let target = dir.join(id);
        let flat = target.with_extension("yaml");
        if old.is_none() {
            let bundled = defaults.join("widgets").join(id);
            ensure!(
                !bundled.with_extension("yaml").is_file() && !bundled.join("widget.yaml").is_file(),
                "'{id}' is bundled with Pleat. Choose another ID with --as"
            );
            ensure!(
                !target.is_symlink() && !target.try_exists()?,
                "{} already exists",
                target.display()
            );
            if !dry_run {
                fs::create_dir_all(dir)?;
            }
        }
        let stage = if dry_run {
            tempfile::tempdir()?
        } else {
            tempfile::tempdir_in(dir)?
        };
        let candidate = stage.path().canonicalize()?.join("package").join(id);
        let removing = origin.is_none();
        let check_flat = || -> Result<()> {
            ensure!(
                !flat.is_symlink() && !flat.try_exists()?,
                "{} already defines '{id}'",
                flat.display()
            );
            Ok(())
        };
        if let Some(origin) = origin {
            check_flat()?;
            let info = self.prepare(origin, stage.path(), &candidate)?;
            if old.as_ref() == Some(&info) {
                println!("{id} is up to date.");
                return Ok(());
            }
            if let Some(commit) = &info.origin.revision {
                println!("Git commit {commit}");
            }
            fs::write(candidate.join(RECEIPT), serde_json::to_vec_pretty(&info)?)?;
        }

        // A fetch may take a while. Recheck both ownership and edits under the lock.
        let lock = if dir.is_dir() {
            Some(fs::File::open(dir)?)
        } else {
            None
        };
        if let Some(lock) = lock.as_ref() {
            lock.try_lock()
                .context("another widget change is in progress")?;
        }
        if !removing {
            check_flat()?;
        }
        let proposal = if removing {
            WidgetChange::Remove
        } else if old.is_some() {
            WidgetChange::Update(candidate.clone())
        } else {
            WidgetChange::Install(candidate.clone())
        };
        validate_widget_change(layout, &defaults, id, proposal)?;
        if let Some(previous) = &old {
            ensure!(
                Receipt::read(&target, id)? == *previous,
                "installation changed, retry"
            );
            previous.check(&target)?;
        }
        if dry_run {
            let verb = if removing {
                "remove"
            } else if old.is_some() {
                "update"
            } else {
                "install"
            };
            println!("Would {verb} {id} at {}", target.display());
        } else if removing {
            fs::rename(&target, stage.path().join("removed"))?;
            println!("Removed {id}.");
        } else {
            let mode = if old.is_some() {
                RenameFlags::EXCHANGE
            } else {
                RenameFlags::NOREPLACE
            };
            renameat_with(CWD, &candidate, CWD, &target, mode)?;
            println!(
                "{} {id} at {}",
                if old.is_some() {
                    "Updated"
                } else {
                    "Installed"
                },
                target.display()
            );
        }
        Ok(())
    }

    fn prepare(&self, mut origin: Source, stage: &Path, candidate: &Path) -> Result<Receipt> {
        let source = origin.fetch(stage)?;
        fs::create_dir(candidate.parent().unwrap())?;
        tree::copy(&source, candidate)?;
        if let Outcome::Error(message) = widget_snapshot(candidate).outcome {
            anyhow::bail!("invalid package '{}': {message}", self.id);
        }
        Ok(Receipt {
            id: self.id.to_owned(),
            origin,
            digest: tree::digest(candidate)?,
        })
    }
}

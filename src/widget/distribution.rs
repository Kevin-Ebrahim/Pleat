mod report;
use super::{
    Operation,
    source::Source,
    tree::{self, RECEIPT},
};
use crate::launcher::Installation;
use anyhow::{Context, Result, ensure};
use pleat::{ChangeProblem, DefinitionInfo, Usage};
use pleat::{WidgetChange, valid_widget_id, validate_widget_change};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use serde::{Deserialize, Serialize};
use std::{
    fs,
    path::{Path, PathBuf},
    process::ExitCode,
};
use tempfile::TempDir;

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

    fn recovery(target: &Path) -> String {
        format!(
            "{} has local changes or could not be verified. Copy your edits elsewhere, restore the original files and permissions from the recorded source, then retry",
            target.display()
        )
    }

    fn check(&self, target: &Path) -> Result<()> {
        let digest = tree::digest(target).with_context(|| Self::recovery(target))?;
        self.verify(target, &digest)
    }

    fn verify(&self, target: &Path, digest: &str) -> Result<()> {
        ensure!(digest == self.digest, Self::recovery(target));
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
            if let Some(reference) = report::git_ref(&origin) {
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

enum Action {
    Install(Receipt),
    Update {
        installed: Receipt,
        proposed: Receipt,
    },
    Remove(Receipt),
}

impl Action {
    fn receipt(&self) -> &Receipt {
        match self {
            Self::Install(r) | Self::Update { proposed: r, .. } | Self::Remove(r) => r,
        }
    }

    fn installed(&self) -> Option<&Receipt> {
        match self {
            Self::Install(_) => None,
            Self::Update { installed, .. } | Self::Remove(installed) => Some(installed),
        }
    }

    fn proposal(&self, candidate: &Path) -> WidgetChange {
        match self {
            Self::Install(_) => WidgetChange::Install(candidate.to_owned()),
            Self::Update { .. } => WidgetChange::Update(candidate.to_owned()),
            Self::Remove(_) => WidgetChange::Remove,
        }
    }
}

struct Details {
    action: Action,
    target: PathBuf,
    candidate: PathBuf,
    installed: Option<DefinitionInfo>,
    proposed: Option<DefinitionInfo>,
    files: Vec<tree::Change>,
    usage: Usage,
}

impl Details {
    fn references(&self) -> impl Iterator<Item = (&str, &pleat::Reference)> {
        self.usage
            .references
            .iter()
            .filter(|(_, r)| r.definition == self.action.receipt().id)
            .map(|(profile, r)| (profile.as_str(), r))
    }

    fn recheck(&self) -> Result<()> {
        if !matches!(self.action, Action::Remove(_)) {
            check_flat(&self.target, &self.action.receipt().id)?;
        }
        if let Some(previous) = self.action.installed() {
            previous.check(&self.target)?;
            ensure!(
                Receipt::read(&self.target, &previous.id)? == *previous,
                "installation changed, retry"
            );
        } else {
            check_vacant(&self.target)?;
        }
        Ok(())
    }
}

enum Blocker {
    InUse,
    Incomplete,
    Invalid(Vec<ChangeProblem>),
    Inspection(anyhow::Error),
}

enum PackagePlan {
    Blocked(Box<Details>, Blocker),
    Unchanged(Box<Details>),
    Preview(Box<Details>),
    Ready(ReadyPlan),
}

// A preview never owns a publication capability. The lock and same-filesystem
// staging directory live until the final rename has completed.
struct ReadyPlan {
    details: Box<Details>,
    stage: TempDir,
    _lock: fs::File,
}

impl ReadyPlan {
    fn apply(self) -> Result<Box<Details>> {
        let plan = self.details;
        let removed = self.stage.path().join("removed");
        plan.recheck()?;
        match plan.action {
            Action::Remove(_) => fs::rename(&plan.target, removed)?,
            Action::Install(_) => renameat_with(
                CWD,
                &plan.candidate,
                CWD,
                &plan.target,
                RenameFlags::NOREPLACE,
            )?,
            Action::Update { .. } => renameat_with(
                CWD,
                &plan.candidate,
                CWD,
                &plan.target,
                RenameFlags::EXCHANGE,
            )?,
        }
        Ok(plan)
    }
}

pub(super) fn run(operation: Operation, layout: &Path, json: bool) -> Result<ExitCode> {
    ensure!(
        layout.file_name().is_some() && !layout.is_dir(),
        "expected a layout file path"
    );
    let dir = layout.with_file_name("widgets");
    if matches!(operation, Operation::List) {
        list(&dir, json)?;
        return Ok(ExitCode::SUCCESS);
    }
    let change = Change::new(operation, &dir)?;
    if change.dry_run
        && change
            .origin
            .as_ref()
            .is_some_and(|s| s.source.starts_with("https://"))
    {
        eprintln!("Fetching the Git package for this dry run.");
    }
    match change.plan(layout, &Installation::locate()?.defaults)? {
        PackagePlan::Blocked(details, blocker) => {
            report::blocked(layout, &details, &blocker);
            return Ok(ExitCode::FAILURE);
        }
        PackagePlan::Unchanged(details) => report::unchanged(layout, &details),
        PackagePlan::Preview(details) => report::summary(layout, &details, true),
        PackagePlan::Ready(ready) => report::summary(layout, ready.apply()?.as_ref(), false),
    }
    Ok(ExitCode::SUCCESS)
}

fn check_flat(target: &Path, id: &str) -> Result<()> {
    let flat = target.with_extension("yaml");
    ensure!(
        !flat.is_symlink() && !flat.try_exists()?,
        "{} already defines '{id}'",
        flat.display()
    );
    Ok(())
}

fn check_vacant(target: &Path) -> Result<()> {
    ensure!(
        !target.is_symlink() && !target.try_exists()?,
        "{} already exists",
        target.display()
    );
    Ok(())
}

struct Change {
    id: String,
    installed: Option<Receipt>,
    origin: Option<Source>,
    dry_run: bool,
}

impl Change {
    fn new(operation: Operation, dir: &Path) -> Result<Self> {
        let existing = |id: &str| {
            ensure!(valid_widget_id(id), "invalid widget ID");
            Receipt::read(&dir.join(id), id)
        };
        Ok(match operation {
            Operation::Install {
                source,
                id,
                reference,
                dry_run,
            } => {
                let origin = Source::new(source, reference)?;
                let id = id.unwrap_or_else(|| origin.default_id().to_owned());
                ensure!(
                    valid_widget_id(&id),
                    "invalid widget ID. Use lowercase letters, digits and hyphens"
                );
                Self {
                    id,
                    installed: None,
                    origin: Some(origin),
                    dry_run,
                }
            }
            Operation::Update {
                id,
                reference,
                dry_run,
            } => {
                let previous = existing(&id)?;
                let mut origin = previous.origin.clone();
                if reference.is_some() {
                    origin.reference = reference;
                }
                Self {
                    id,
                    installed: Some(previous),
                    origin: Some(origin),
                    dry_run,
                }
            }
            Operation::Remove { id, dry_run } => {
                let previous = existing(&id)?;
                Self {
                    id,
                    installed: Some(previous),
                    origin: None,
                    dry_run,
                }
            }
            _ => unreachable!(),
        })
    }

    fn plan(self, layout: &Path, defaults: &Path) -> Result<PackagePlan> {
        let Self {
            id,
            installed,
            origin,
            dry_run,
        } = self;
        let dir = layout.with_file_name("widgets");
        let target = dir.join(&id);
        let before = if let Some(previous) = &installed {
            let (digest, entries) =
                tree::inspect(&target).with_context(|| Receipt::recovery(&target))?;
            previous.verify(&target, &digest)?;
            entries
        } else {
            let bundled = defaults.join("widgets").join(&id);
            ensure!(
                !bundled.with_extension("yaml").is_file() && !bundled.join("widget.yaml").is_file(),
                "'{id}' is bundled with Pleat. Choose another ID with --as"
            );
            check_vacant(&target)?;
            tree::Inventory::new()
        };
        if let Some(origin) = &origin {
            origin.check_destination(&dir)?;
            check_flat(&target, &id)?;
        }
        if !dry_run && installed.is_none() {
            fs::create_dir_all(&dir)?;
        }
        // Staging beside the destination gives previews the same inherited
        // permissions (including setgid) as publication. A first dry run
        // must not create the personal layout or widgets directory.
        let mut parent = dir.as_path();
        while !parent.try_exists()? {
            ensure!(
                !parent.is_symlink(),
                "broken destination link at {}",
                parent.display()
            );
            parent = parent.parent().context("missing destination parent")?;
        }
        let stage = tempfile::tempdir_in(parent)?;
        let candidate = stage.path().canonicalize()?.join("package").join(&id);
        let (action, after) = if let Some(mut origin) = origin {
            let source = origin.fetch(stage.path())?;
            fs::create_dir(candidate.parent().unwrap())?;
            tree::copy(&source, &candidate).with_context(|| report::source(&origin))?;
            let (digest, entries) = tree::inspect(&candidate)?;
            let proposed = Receipt {
                id: id.clone(),
                origin,
                digest,
            };
            fs::write(
                candidate.join(RECEIPT),
                serde_json::to_vec_pretty(&proposed)?,
            )?;
            let action = match installed {
                Some(installed) => Action::Update {
                    installed,
                    proposed,
                },
                None => Action::Install(proposed),
            };
            (action, entries)
        } else {
            (
                Action::Remove(installed.context("missing installation receipt")?),
                tree::Inventory::new(),
            )
        };

        let lock = if dir.is_dir() {
            let file = fs::File::open(&dir)?;
            file.try_lock()
                .context("another widget change is in progress")?;
            Some(file)
        } else {
            None
        };
        let mut details = Box::new(Details {
            installed: action
                .installed()
                .and_then(|_| DefinitionInfo::read(&target).ok()),
            proposed: None,
            files: tree::changes(before, after),
            usage: Usage::default(),
            target,
            candidate,
            action,
        });
        if let Action::Update {
            installed,
            proposed,
        } = &details.action
            && installed == proposed
        {
            details.recheck()?;
            return Ok(PackagePlan::Unchanged(details));
        }

        let change = details.action.proposal(&details.candidate);
        let assessment = match validate_widget_change(layout, defaults, &id, change) {
            Ok(assessment) => assessment,
            Err(error) => return Ok(PackagePlan::Blocked(details, Blocker::Inspection(error))),
        };
        details.usage = assessment.usage;
        if matches!(details.action, Action::Remove(_)) {
            if details.references().next().is_some() {
                return Ok(PackagePlan::Blocked(details, Blocker::InUse));
            }
        } else {
            details.proposed = assessment.proposed;
            if !assessment.problems.is_empty() {
                return Ok(PackagePlan::Blocked(
                    details,
                    Blocker::Invalid(assessment.problems),
                ));
            }
        }
        if !details.usage.unchecked.is_empty() {
            return Ok(PackagePlan::Blocked(details, Blocker::Incomplete));
        }
        if dry_run {
            details.recheck()?;
            Ok(PackagePlan::Preview(details))
        } else {
            Ok(PackagePlan::Ready(ReadyPlan {
                details,
                stage,
                _lock: lock.context("missing widgets directory")?,
            }))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn publication_rechecks_the_installation_after_planning() -> Result<()> {
        let root = tempfile::tempdir()?;
        let layout = root.path().join("pleat.yaml");
        let defaults = Path::new(env!("CARGO_MANIFEST_DIR")).join("config");
        let source = root.path().join("note");
        let dir = root.path().join("widgets");
        let installed = dir.join("note");
        fs::create_dir(&source)?;
        fs::write(source.join("widget.yaml"), "source: timer")?;
        let plan = |operation| -> Result<ReadyPlan> {
            let change = Change::new(operation, &dir)?;
            let PackagePlan::Ready(ready) = change.plan(&layout, &defaults)? else {
                anyhow::bail!("expected a ready plan")
            };
            Ok(ready)
        };
        let install = || Operation::Install {
            source: source.display().to_string(),
            id: None,
            reference: None,
            dry_run: false,
        };
        let update = || Operation::Update {
            id: "note".into(),
            reference: None,
            dry_run: false,
        };
        let remove = || Operation::Remove {
            id: "note".into(),
            dry_run: false,
        };
        let ready = plan(install())?;
        fs::write(dir.join("note.yaml"), "source: audio")?;
        assert!(ready.apply().is_err());
        assert!(!installed.exists());
        fs::remove_file(dir.join("note.yaml"))?;
        plan(install())?.apply()?;
        fs::write(source.join("widget.yaml"), "source: stopwatch")?;
        let receipt = installed.join(RECEIPT);
        let original = fs::read(&receipt)?;
        let manifest = installed.join("widget.yaml");
        for operation in [update(), remove()] {
            let ready = plan(operation)?;
            fs::write(&manifest, "source: audio")?;
            assert!(ready.apply().is_err());
            assert_eq!(fs::read_to_string(&manifest)?, "source: audio");
            assert_eq!(fs::read(&receipt)?, original);
            fs::write(&manifest, "source: timer")?;
        }
        let ready = plan(update())?;
        let mut changed = Receipt::read(&installed, "note")?;
        changed.origin.source.push_str("-changed");
        fs::write(&receipt, serde_json::to_vec(&changed)?)?;
        assert!(ready.apply().is_err());
        assert_eq!(Receipt::read(&installed, "note")?, changed);
        assert_eq!(fs::read_to_string(&manifest)?, "source: timer");
        Ok(())
    }
}

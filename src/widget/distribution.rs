use super::{
    Operation,
    source::Source,
    tree::{self, RECEIPT},
};
use crate::{
    launcher::Installation,
    terminal::{constraints, path, value},
};
use anyhow::{Context, Result, ensure};
use pleat::{Manifest, RejectedSetting, Usage};
use pleat::{WidgetChange, valid_widget_id, validate_widget_change};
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
            "{} has local changes. Copy your edits elsewhere, restore the original files from the recorded source, then retry",
            target.display()
        );
        Ok(())
    }
}

fn list(dir: &Path, layout: &Path, json: bool, unused: bool, modified: bool) -> Result<()> {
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
    if modified {
        rows.retain(|r| r.modified)
    }
    let usage = if (unused || !json) && !rows.is_empty() {
        package_usage(layout, &Installation::locate()?.defaults, unused)?
    } else {
        None
    };
    let used = |id: &str| {
        usage
            .as_ref()
            .is_some_and(|u| u.references.iter().any(|(_, r)| r.definition == id))
    };
    if unused {
        rows.retain(|r| !used(&r.receipt.id))
    }
    if json {
        println!("{}", serde_json::to_string(&rows)?);
    } else {
        println!(
            "{} managed package{} in {}",
            rows.len(),
            if rows.len() == 1 { "" } else { "s" },
            path(dir)
        );
        for row in rows {
            let id = &row.receipt.id;
            let version = Manifest::read(&dir.join(id))
                .ok()
                .and_then(|m| m.fields.get("metadata")?.get("version").map(value))
                .unwrap_or_default();
            let state = match &usage {
                None => "unknown",
                Some(_) if used(id) => "in use",
                Some(u) if u.skipped.is_empty() => "unused",
                Some(_) => "unused in checked profiles",
            };
            let origin = row.receipt.origin;
            let source = origin
                .source
                .strip_prefix("https://")
                .map(|s| s.trim_end_matches(".git").to_owned())
                .unwrap_or_else(|| path(Path::new(&origin.source)));
            println!(
                "  {id:<18} {version:<10} {state}{}  {}",
                if row.modified { ", modified" } else { "" },
                source.escape_debug()
            );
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
        Operation::List { unused, modified } => list(&dir, layout, json, unused, modified)?,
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
        if let Some(origin) = &origin {
            origin.check_destination(dir)?;
        }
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
        let mut proposed = None;
        if let Some(origin) = origin {
            if dry_run && origin.source.starts_with("https://") {
                eprintln!("Fetching the Git package for this dry run.");
            }
            check_flat()?;
            let info = self.prepare(origin, stage.path(), &candidate)?;
            fs::write(candidate.join(RECEIPT), serde_json::to_vec_pretty(&info)?)?;
            proposed = Some(info);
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
        let usage = validate_widget_change(layout, &defaults, id, proposal).map_err(|error| {
            explain(error, &candidate, &target, proposed.as_ref(), old.is_some())
        })?;
        if let Some(previous) = &old {
            ensure!(
                Receipt::read(&target, id)? == *previous,
                "installation changed, retry"
            );
            previous.check(&target)?;
        }
        let plan = Plan::describe(
            self,
            &target,
            &candidate,
            old.as_ref(),
            proposed.as_ref(),
            usage,
        )?;
        if old == proposed {
            println!("{id} is up to date.");
        } else if dry_run {
            println!("Would {} {id} at {}", plan.verb, path(&target));
        } else if removing {
            fs::rename(&target, stage.path().join("removed"))?;
            println!("Removed {id} from {}.", path(&target));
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
                path(&target)
            );
        }
        for line in plan.lines {
            println!("{line}")
        }
        if dry_run {
            println!("No files installed, replaced or removed.")
        }
        if !plan.missing.is_empty() {
            eprintln!(
                "Still missing {}: {}",
                plan.missing.len(),
                plan.missing.join(", ")
            );
        } else if !dry_run && !removing && layout.is_file() {
            println!(
                "Check with pleat check --config {}",
                crate::terminal::quote(layout)
            );
        }
        Ok(())
    }

    fn prepare(&self, mut origin: Source, stage: &Path, candidate: &Path) -> Result<Receipt> {
        let source = origin.fetch(stage)?;
        fs::create_dir(candidate.parent().unwrap())?;
        tree::copy(&source, candidate).map_err(|e| {
            anyhow::anyhow!(
                "{}",
                format!("{e:#}")
                    .replace(&*source.to_string_lossy(), &origin.source)
                    .replace(&*candidate.to_string_lossy(), &origin.source)
            )
        })?;
        Ok(Receipt {
            id: self.id.to_owned(),
            origin,
            digest: tree::digest(candidate)?,
        })
    }
}

fn explain(
    error: anyhow::Error,
    candidate: &Path,
    target: &Path,
    proposed: Option<&Receipt>,
    installed: bool,
) -> anyhow::Error {
    let Some(receipt) = proposed else {
        return error;
    };
    let source = &receipt.origin;
    let location = match &source.reference {
        Some(reference) => format!("{}@{reference}", source.source),
        None => source.source.clone(),
    };
    let mut message = format!("{error:#}").replace(&*candidate.to_string_lossy(), &location);
    if let Some(problem) = error.downcast_ref::<RejectedSetting>()
        && let Ok(current) = Manifest::read(target)
        && let Some(spec) = current
            .fields
            .get("settings")
            .and_then(|s| s.get(&problem.key))
    {
        message.push_str(&format!(
            "\n  Installed    {}\n  Proposed     {}",
            constraints(spec),
            constraints(&problem.spec)
        ));
    }
    if installed {
        message.push_str("\nThe installed copy is unchanged.")
    }
    anyhow::anyhow!(message)
}

struct Plan {
    verb: &'static str,
    lines: Vec<String>,
    missing: Vec<String>,
}

impl Plan {
    fn describe(
        change: &Change,
        target: &Path,
        candidate: &Path,
        old: Option<&Receipt>,
        new: Option<&Receipt>,
        usage: Usage,
    ) -> Result<Self> {
        let id = change.id;
        let (verb, receipt) = match (old, new) {
            (None, Some(r)) => ("install", r),
            (Some(_), Some(r)) => ("update", r),
            (Some(r), None) => ("remove", r),
            _ => unreachable!(),
        };
        let manifest = Manifest::read(if new.is_some() { candidate } else { target })?;
        let meta =
            |m: &Manifest, k: &str| m.fields.get("metadata").and_then(|x| x.get(k)).map(value);
        let name = meta(&manifest, "name").unwrap_or_else(|| id.into());
        let mut lines = vec![
            format!("  Widget       {name} ({id}, {})", manifest.kind()),
            format!("  Source       {}", path(Path::new(&receipt.origin.source))),
            format!("  Layout       {} (only this layout)", path(change.layout)),
        ];
        let mut field = |key: &str, before: Option<String>, after: Option<String>| {
            if before.is_none() && after.is_none() {
                return;
            }
            let next = after.unwrap_or_else(|| "none".into());
            let text = match before {
                Some(prev) if prev != next => format!("{prev} → {next}"),
                _ => next,
            };
            lines.push(format!("  {key:<13}{text}"));
        };
        let previous = old.filter(|_| new.is_some());
        field(
            "Ref",
            previous.and_then(|r| r.origin.reference.clone()),
            receipt.origin.reference.clone(),
        );
        field(
            "Commit",
            previous.and_then(|r| r.origin.revision.clone()),
            receipt.origin.revision.clone(),
        );
        let installed = previous.and_then(|_| Manifest::read(target).ok());
        field(
            "Version",
            installed.as_ref().and_then(|m| meta(m, "version")),
            meta(&manifest, "version"),
        );
        let before = if old.is_some() {
            tree::inventory(target)?
        } else {
            Default::default()
        };
        let after = if new.is_some() {
            tree::inventory(candidate)?
        } else {
            Default::default()
        };
        for file in before
            .keys()
            .chain(after.keys())
            .collect::<std::collections::BTreeSet<_>>()
        {
            let action = match (before.get(file), after.get(file)) {
                (None, Some(_)) => "Added",
                (Some(_), None) => "Removed",
                (a, b) if a != b => "Changed",
                _ => continue,
            };
            let flag = if after.get(file).is_some_and(tree::File::executable) {
                "  executable"
            } else {
                ""
            };
            lines.push(format!(
                "  {action:<13}{}{flag}",
                file.display().to_string().escape_debug()
            ));
        }
        let mut used = false;
        for (profile, r) in usage.references.iter().filter(|(_, r)| r.definition == id) {
            lines.push(format!("  {profile:<13}{}  {}", r.instance, r.placement));
            used = true;
        }
        if !used && old.is_none() {
            lines.push(if manifest.fields.contains_key("activity") {
                format!("Add {id} to dynamic.activities in the clock island.")
            } else {
                format!("Add {id} to an island's widgets list.")
            });
        }
        lines.push(format!("Checked {}.", usage.checked.join(", ")));
        for name in usage.skipped {
            eprintln!("Skipped unavailable profile '{name}'")
        }
        Ok(Self {
            verb,
            lines,
            missing: usage.missing.into_iter().collect(),
        })
    }
}

// Only the --unused filter requires a successful cross-profile scan.
fn package_usage(layout: &Path, defaults: &Path, required: bool) -> Result<Option<Usage>> {
    let usage = match pleat::usage(layout, defaults) {
        Ok(usage) => usage,
        Err(error) if required => return Err(error.context("Cannot check usage")),
        Err(error) => {
            eprintln!("Usage unknown: {error:#}");
            return Ok(None);
        }
    };
    if !usage.skipped.is_empty() {
        eprintln!(
            "Usage covers only {}. Skipped unavailable profiles: {}",
            usage.checked.join(", "),
            usage.skipped.join(", ")
        );
    }
    Ok(Some(usage))
}

pub(super) fn details(manifest: &Manifest, layout: &Path) -> Result<()> {
    if !manifest.path.ends_with("widget.yaml") {
        return Ok(());
    }
    let Some(dir) = manifest.path.parent() else {
        return Ok(());
    };
    if !dir.join(RECEIPT).is_file() {
        return Ok(());
    }
    let receipt = Receipt::read(dir, &manifest.id)?;
    println!(
        "\nManaged package\n  Directory    {}\n  Source       {}",
        path(dir),
        path(Path::new(&receipt.origin.source))
    );
    if let Some(reference) = &receipt.origin.reference {
        println!("  Ref          {reference}")
    }
    if let Some(commit) = &receipt.origin.revision {
        println!("  Commit       {commit}")
    }
    println!(
        "  Local edits  {}",
        if receipt.check(dir).is_err() {
            "yes"
        } else {
            "no"
        }
    );
    println!(
        "  Files        {}",
        tree::inventory(dir)?
            .keys()
            .map(|p| p.display().to_string().escape_debug().to_string())
            .collect::<Vec<_>>()
            .join(", ")
    );
    let installation = Installation::locate()?;
    let personal = crate::layout::personal();
    let selected = if layout == installation.defaults.join("pleat.yaml")
        && dir.starts_with(personal.with_file_name("widgets"))
    {
        &personal
    } else {
        layout
    };
    let Some(usage) = package_usage(selected, &installation.defaults, false)? else {
        return Ok(());
    };
    println!("\nUsage across profiles");
    let mut any = false;
    for (profile, r) in usage
        .references
        .iter()
        .filter(|(_, r)| r.definition == manifest.id)
    {
        println!("  {profile:<14} {:<15} {}", r.instance, r.placement);
        any = true;
    }
    if !any {
        println!("  Unused in the checked profiles.")
    }
    Ok(())
}

use super::*;
use crate::terminal::{self, path, printable, reference, value};

// A missing profile file is skipped by both removal and inspection. A profile
// that exists but cannot be read prevents a reliable negative answer.
fn scan(layout: &Path, defaults: &Path) -> Option<Usage> {
    let usage = match pleat::usage(layout, defaults) {
        Ok(usage) => usage,
        Err(error) => {
            eprintln!("Usage unknown: {}", diagnostic(&error));
            return None;
        }
    };
    for (profile, error) in &usage.unchecked {
        eprintln!(
            "Usage unknown in profile {}: {}",
            printable(profile),
            diagnostic(error)
        );
    }
    if !usage.skipped.is_empty() {
        eprintln!(
            "Skipped unavailable profiles: {}. Usage covers only {}.",
            printable(&usage.skipped.join(", ")),
            printable(&usage.checked.join(", "))
        );
    }
    Some(usage)
}

fn diagnostic(error: &anyhow::Error) -> String {
    printable(&pleat::render_error(error, path, terminal::leading_path))
}

fn state(usage: Option<&Usage>, id: &str) -> &'static str {
    match usage {
        Some(u) if u.references_to(id).next().is_some() => "in use",
        Some(u) if u.unchecked.is_empty() && u.skipped.is_empty() => "unused",
        Some(u) if u.unchecked.is_empty() => "unused in checked profiles",
        _ => "usage unknown",
    }
}

pub(super) fn list(
    dir: &Path,
    layout: &Path,
    json: bool,
    unused: bool,
    modified: bool,
) -> Result<()> {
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
    // Unfiltered JSON is the local receipt inventory. Reading it and checking
    // for edits must work even if the layout cannot be opened.
    let usage = if (unused || !json) && !rows.is_empty() {
        scan(layout, &Installation::locate()?.defaults)
    } else {
        None
    };
    if unused && !rows.is_empty() {
        let usage = usage
            .as_ref()
            .filter(|u| u.unchecked.is_empty())
            .context("Cannot check usage in all available profiles")?;
        rows.retain(|row| usage.references_to(&row.receipt.id).next().is_none());
    }
    if json {
        println!("{}", serde_json::to_string(&rows)?);
        return Ok(());
    }
    println!(
        "{} managed package{} in {}",
        rows.len(),
        if rows.len() == 1 { "" } else { "s" },
        printable(&path(dir))
    );
    for row in rows {
        let id = &row.receipt.id;
        let version = DefinitionInfo::read(&dir.join(id))
            .ok()
            .and_then(|m| m.metadata?.get("version").map(value))
            .unwrap_or_default();
        let origin = &row.receipt.origin.source;
        let source = origin
            .strip_prefix("https://")
            .map(|s| s.trim_end_matches(".git").to_owned())
            .unwrap_or_else(|| path(Path::new(origin)));
        println!(
            "  {id:<18} {version:<10} {}{}  {}",
            state(usage.as_ref(), id),
            if row.modified { ", modified" } else { "" },
            printable(&source)
        );
    }
    Ok(())
}

pub(in crate::widget) fn details(layout: &Path, defaults: &Path, id: &str, instance: Option<&str>) {
    // The selected instance and a definition with the same name can belong
    // to different packages. Receipts survive an invalid or deleted manifest.
    let mut packages = Vec::new();
    for name in std::iter::once(id).chain(instance.filter(|target| *target != id)) {
        if !valid_widget_id(name) {
            continue;
        }
        let dir = layout.with_file_name("widgets").join(name);
        let marker = dir.join(RECEIPT);
        if dir.is_symlink()
            || marker
                .symlink_metadata()
                .is_err_and(|e| e.kind() == std::io::ErrorKind::NotFound)
        {
            continue;
        }
        match Receipt::read(&dir, name) {
            Ok(receipt) => packages.push((receipt, dir)),
            Err(error) => eprintln!(
                "Warning: cannot inspect package '{name}': {}",
                diagnostic(&error)
            ),
        }
    }
    if packages.is_empty() {
        return;
    }
    let usage = scan(layout, defaults);
    for (receipt, dir) in packages {
        let id = &receipt.id;
        let origin = &receipt.origin;
        let source = if report::git_ref(origin).is_some() {
            origin.source.clone()
        } else {
            path(Path::new(&origin.source))
        };
        println!(
            "\nManaged package · {id}\n  Directory    {}\n  Source       {}",
            printable(&path(&dir)),
            printable(&source)
        );
        if let Some(git_ref) = report::git_ref(origin) {
            println!("  Ref          {}", printable(git_ref));
        }
        if let Some(commit) = &origin.revision {
            println!("  Commit       {}", printable(commit));
        }
        match tree::inspect(&dir) {
            Ok((digest, files)) => {
                println!(
                    "  Local edits  {}",
                    if digest == receipt.digest {
                        "no"
                    } else {
                        "yes"
                    }
                );
                let files = files
                    .iter()
                    .filter(|(p, _)| !p.as_os_str().is_empty())
                    .map(|(p, entry)| {
                        let suffix = if matches!(entry, tree::Entry::Directory { .. }) {
                            "/"
                        } else {
                            ""
                        };
                        format!("{}{suffix}", printable(&p.to_string_lossy()))
                    })
                    .collect::<Vec<_>>();
                println!(
                    "  Files        {}",
                    if files.is_empty() {
                        "none".into()
                    } else {
                        files.join(", ")
                    }
                );
            }
            Err(error) => {
                println!("  Local edits  modified or unverifiable");
                eprintln!("Cannot inspect files for '{id}': {}", diagnostic(&error));
            }
        }
        println!("\nUsage across profiles");
        let mut references = usage.iter().flat_map(|u| u.references_to(id)).peekable();
        if references.peek().is_none() {
            println!("  {}", state(usage.as_ref(), id));
        }
        for (profile, r) in references {
            println!(
                "  {:<14} {:<15} {}  {}:{}",
                printable(profile),
                printable(&r.instance),
                printable(&reference(r)),
                printable(&path(&r.site.file)),
                r.site.line
            );
        }
    }
}

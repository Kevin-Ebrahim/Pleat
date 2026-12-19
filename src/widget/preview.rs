use crate::terminal::value;
use anyhow::Result;
use pleat::{Manifest, Snapshot};
use std::{fs, io, path::Path};

pub fn quote(file: &Path) -> String {
    let s = file.to_string_lossy();
    if s.bytes()
        .all(|b| b.is_ascii_alphanumeric() || b"./_-".contains(&b))
    {
        return s.into_owned();
    }
    format!("'{}'", s.replace('\'', "'\"'\"'"))
}

fn files(manifest: &Manifest, snapshot: &Snapshot) -> Vec<String> {
    let root = manifest.path.parent().unwrap();
    snapshot
        .watch
        .iter()
        .filter(|p| p.is_file() && p.starts_with(root))
        .map(|p| p.strip_prefix(root).unwrap().display().to_string())
        .collect()
}

pub fn intro(manifest: &Manifest, snapshot: &Snapshot, overrides: &[String]) {
    let name = manifest
        .fields
        .get("metadata")
        .and_then(|meta| meta.get("name"))
        .map(value)
        .unwrap_or_else(|| manifest.id.clone());
    let theme = if pleat::xdg("XDG_STATE_HOME", ".local/state")
        .join("omarchy/current/theme/colors.toml")
        .is_file()
    {
        "Omarchy"
    } else {
        "Pleat defaults"
    };
    println!(
        "Previewing {name}\n\n  Type       {}\n  Theme      {theme}\n  Watching   {}\n",
        manifest.kind(),
        files(manifest, snapshot).join(", ")
    );
    show_overrides(overrides);
    let hint = if manifest.fields.contains_key("activity") {
        "Click the activity beside the clock."
    } else if manifest.fields.contains_key("popup") {
        "Click to open the popup."
    } else {
        "Try the widget's action."
    };
    println!("{hint} Save to reload. Ctrl+C to stop.");
}

pub fn check(manifest: &Manifest, snapshot: &Snapshot, overrides: &[String]) -> Result<()> {
    super::lookup::describe(manifest);
    show_overrides(overrides);
    println!("Files        {}", files(manifest, snapshot).join(", "));
    let data = serde_json::to_value(snapshot)?;
    let config = &data["config"];
    for key in ["widgets", "auxiliary"] {
        for w in config[key]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|w| w["id"] == manifest.id)
        {
            for (field, args) in [
                ("status", &w["status"]),
                ("action", &w["action"]),
                ("power_command", &w["power_command"]),
                ("profile_command", &w["profile_command"]),
                ("slider.set", &w["slider"]["set"]),
                ("selection.set", &w["selection"]["set"]),
            ] {
                if args.is_array() {
                    println!("  {field:<14} {args}")
                }
            }
        }
    }
    println!("Definition valid. Commands and QML have not run and can still fail at runtime.");
    Ok(())
}

pub fn log(manifest: &Path, verbose: bool) -> Result<()> {
    for line in io::stdin().lines() {
        let line = line?;
        if let Some((_, event)) = line.split_once("PLEAT_PREVIEW ") {
            println!("{event}");
            if let Some((_, tail)) = event.split_once(": line ")
                && let Ok(n) = tail.split(':').next().unwrap_or("").parse::<usize>()
            {
                excerpt(manifest, n);
            }
        } else if verbose
            || !(line.trim_start().starts_with("INFO") || line.trim_start().starts_with("DEBUG"))
        {
            if line.contains(".qml") && (line.contains("WARN") || line.contains("ERROR")) {
                eprintln!("QML error: {line}");
                if let Some((url, pos)) = line.rsplit_once('[')
                    && let Ok(n) = pos.split(':').next().unwrap_or("").parse::<usize>()
                    && let Some(dir) = manifest.parent()
                    && let Some((_, file)) = url.split_once("file://")
                    && let Some(name) =
                        Path::new(file.split('?').next().unwrap_or(file)).file_name()
                {
                    excerpt(&dir.join(name), n);
                }
            } else {
                eprintln!("{line}")
            }
        }
    }
    Ok(())
}

fn excerpt(file: &Path, n: usize) {
    if n > 0
        && file.is_file()
        && let Ok(text) = fs::read_to_string(file)
        && let Some(source) = text.lines().nth(n - 1)
    {
        eprintln!("  {n} │ {}", source.escape_debug())
    }
}

fn show_overrides(overrides: &[String]) {
    let mut keys = std::collections::BTreeSet::new();
    for option in overrides.iter().rev() {
        if let Some((key, raw)) = option.split_once('=')
            && keys.insert(key)
        {
            println!("  {key:<14} {}    override", raw.escape_debug());
        }
    }
}

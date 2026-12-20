use crate::terminal::{self, printable, value};
use anyhow::Result;
use pleat::{Failure, Snapshot, Standalone, Widget};
use std::{fs, io, path::Path};

fn palette() -> std::path::PathBuf {
    pleat::xdg("XDG_STATE_HOME", ".local/state").join("omarchy/current/theme/colors.toml")
}

fn files(manifest: &Standalone, snapshot: &Snapshot, include_theme: bool) -> String {
    let theme = palette();
    let root = manifest.definition.path.parent().unwrap();
    snapshot
        .watch
        .iter()
        .filter(|p| (include_theme || **p != theme) && p.is_file())
        .map(|p| {
            let name = match p.strip_prefix(root) {
                Ok(relative) => relative.display().to_string(),
                Err(_) => terminal::path(p),
            };
            printable(&name)
        })
        .collect::<Vec<_>>()
        .join(", ")
}

pub fn intro(manifest: &Standalone, widget: &Widget, snapshot: &Snapshot) {
    let name = manifest
        .definition
        .metadata
        .as_ref()
        .and_then(|meta| meta.get("name"))
        .map(value)
        .unwrap_or_else(|| manifest.id.clone());
    let theme = if palette().is_file() {
        "Omarchy"
    } else {
        "Pleat defaults"
    };
    println!(
        "Previewing {name}\n\n  Type       {}\n  Theme      {theme}\n  Watching   {}\n",
        manifest.definition.kind,
        files(manifest, snapshot, true)
    );
    let hint = if widget.activity_qml().is_some() {
        "Click the activity beside the clock."
    } else if widget.interaction("left") == Some("popup") {
        "Click to open the popup."
    } else if widget.interaction("right") == Some("popup") {
        "Right-click to open the popup."
    } else if widget.interaction("middle") == Some("popup") {
        "Middle-click to open the popup."
    } else if widget.interaction("left") == Some("action") {
        "Click to run the action."
    } else {
        "Preview the widget in the bar."
    };
    println!("{hint} Save to reload. Ctrl+C to stop.");
}

pub fn check(manifest: &Standalone, widget: &Widget, snapshot: &Snapshot) {
    super::lookup::describe(&manifest.id, &manifest.definition);
    println!("Files        {}", files(manifest, snapshot, false));
    for (field, args) in widget.commands() {
        println!("  {field:<14} {args}")
    }
    println!("Definition valid. Commands and QML have not run and can still fail at runtime.");
}

pub fn rejection(snapshot: &Snapshot) {
    let report = &snapshot.inspection;
    let problem = &report.errors[0];
    terminal::print_error(&terminal::diagnostic(problem));
    let Some(input) = &report.standalone else {
        return;
    };
    // A standalone library can only supply its own provider.
    if !matches!(&problem.failure, Failure::Provider(id) if id != &input.id) {
        return;
    }
    eprintln!("Standalone checks cannot resolve popups supplied by a layout.");
    let dir = input.definition.path.parent().unwrap();
    if !input.packaged {
        eprintln!(
            "Place this file in the layout's widgets directory and run pleat check --config path/to/pleat.yaml"
        );
    } else if dir.join(super::tree::RECEIPT).is_file() {
        eprintln!("Try pleat widget update {} --dry-run", input.id);
    } else {
        eprintln!(
            "Try pleat widget install {} --dry-run --config path/to/pleat.yaml",
            terminal::quote(dir)
        );
    }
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
                    && let Some(path) = component_file(dir, file)
                {
                    excerpt(&path, n);
                }
            } else {
                eprintln!("{line}")
            }
        }
    }
    Ok(())
}

// Quickshell diagnostics carry the versioned file URL. Resolve the whole
// path so a nested panel cannot pick up a namesake in the package root.
fn component_file(dir: &Path, file: &str) -> Option<std::path::PathBuf> {
    use std::{ffi::OsString, os::unix::ffi::OsStringExt};
    let mut bytes = file.split('?').next()?.bytes();
    let mut decoded = Vec::new();
    while let Some(byte) = bytes.next() {
        decoded.push(if byte == b'%' {
            let hex = [bytes.next()?, bytes.next()?];
            u8::from_str_radix(std::str::from_utf8(&hex).ok()?, 16).ok()?
        } else {
            byte
        });
    }
    let path = Path::new(&OsString::from_vec(decoded))
        .canonicalize()
        .ok()?;
    (path.extension()? == "qml" && path.starts_with(dir.canonicalize().ok()?)).then_some(path)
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

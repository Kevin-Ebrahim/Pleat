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

#[derive(serde::Deserialize)]
struct Event {
    time: String,
    revision: std::num::NonZeroU64,
    #[serde(flatten)]
    kind: EventKind,
}

#[derive(serde::Deserialize)]
#[serde(tag = "event", rename_all = "camelCase")]
enum EventKind {
    Ready,
    Accepted {
        files: Vec<String>,
        recovered: bool,
        changed: bool,
    },
    Rejected {
        file: String,
        diagnostic: String,
    },
    Failed {
        diagnostic: String,
    },
    Loaded {
        file: String,
    },
    LoadFailed {
        file: String,
        reason: Option<String>,
    },
}

impl Event {
    fn show(self) {
        let time = printable(&self.time);
        let revision = self.revision;
        let message = match self.kind {
            EventKind::Ready => "Ready".to_owned(),
            EventKind::Accepted {
                files,
                recovered,
                changed,
            } => {
                let action = if recovered {
                    "Recovered"
                } else if !changed {
                    "Unchanged"
                } else if files.iter().any(|f| f.ends_with(".qml")) {
                    "Changed"
                } else {
                    "Accepted"
                };
                let names = if files.is_empty() {
                    "definition".to_owned()
                } else {
                    printable(&files.join(", "))
                };
                format!("{action} {names}")
            }
            EventKind::Loaded { file } => format!("Loaded {}", printable(&file)),
            EventKind::LoadFailed { file, reason } => {
                eprintln!(
                    "{time}   Could not load {}, revision {revision}",
                    printable(&file)
                );
                if let Some(reason) = reason {
                    eprintln!("           {}", printable(&reason));
                }
                return;
            }
            EventKind::Rejected { file, diagnostic } => {
                eprintln!(
                    "{time}   Rejected {}  {}",
                    printable(&file),
                    printable(&diagnostic)
                );
                eprintln!("{time}   Still showing revision {revision}");
                return;
            }
            EventKind::Failed { diagnostic } => {
                eprintln!("{time}   Validation failed  {}", printable(&diagnostic));
                eprintln!("{time}   Still showing revision {revision}");
                return;
            }
        };
        println!("{time}   {message}, revision {revision}");
    }
}

pub fn log(manifest: &Path, verbose: bool) -> Result<()> {
    let channel = std::env::var("PLEAT_PREVIEW_CHANNEL")?;
    for line in io::stdin().lines() {
        let line = line?;
        if let Some((_, data)) = line.split_once(&channel) {
            match serde_json::from_str::<Event>(data) {
                Ok(event) => event.show(),
                Err(error) => eprintln!("Invalid preview event: {error}"),
            }
            continue;
        }
        let log = line.trim_start();
        if !verbose && (log.starts_with("INFO") || log.starts_with("DEBUG")) {
            continue;
        }
        if line.contains(".qml") && (log.starts_with("WARN") || log.starts_with("ERROR")) {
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

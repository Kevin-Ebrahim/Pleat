use crate::terminal::{self, printable, value};
use anyhow::Result;
use pleat::{Failure, Outcome, Snapshot, Standalone, Widget};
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

// Freeze the excerpt with the validation result. The file may already
// contain another edit by the time the terminal receives the event.
#[derive(serde::Serialize, serde::Deserialize)]
struct Excerpt {
    file: std::path::PathBuf,
    line: usize,
    text: String,
}

fn source(snapshot: &Snapshot) -> Option<Excerpt> {
    let report = &snapshot.inspection;
    let problem = report.errors.first()?;
    let (file, line) = problem.source_location().or_else(|| {
        // Some older schema checks still use a leading document location.
        // Only accept one belonging to the actual definition.
        let file = &report.standalone.as_ref()?.definition.path;
        let message = problem.to_string();
        let rest = message
            .strip_prefix(file.to_str()?)?
            .strip_prefix(": line ")?;
        Some((file.as_path(), rest.split_once(':')?.0.parse().ok()?))
    })?;
    let text = fs::read_to_string(file).ok()?;
    let text = text.lines().nth(line.checked_sub(1)?)?;
    Some(Excerpt {
        file: file.to_owned(),
        line,
        text: text.to_owned(),
    })
}

impl Excerpt {
    fn show(&self) {
        eprintln!("  {} │ {}", self.line, self.text.escape_debug());
    }
}

// Private preview fields travel with the accepted snapshot, never in
// public widget check JSON. Only activities load eagerly.
pub fn report(snapshot: &Snapshot) -> Result<String> {
    #[derive(serde::Serialize)]
    struct Report<'a, T> {
        #[serde(flatten)]
        runtime: T,
        activity: Option<&'a str>,
        popup: Option<&'a str>,
        excerpt: Option<Excerpt>,
    }
    let widget = match (&snapshot.outcome, &snapshot.inspection.standalone) {
        (Outcome::Config(config), Some(input)) => config.widget(&input.id),
        _ => None,
    };
    Ok(serde_json::to_string(&Report {
        runtime: snapshot.runtime_report(terminal::diagnostic),
        activity: widget.and_then(Widget::activity_qml),
        popup: widget.and_then(Widget::popup_qml),
        excerpt: source(snapshot),
    })?)
}

pub fn rejection(snapshot: &Snapshot) {
    let report = &snapshot.inspection;
    let problem = &report.errors[0];
    terminal::print_error(&terminal::diagnostic(problem));
    if let Some(excerpt) = source(snapshot) {
        excerpt.show();
    }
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
        files: Vec<String>,
        excerpt: Option<Excerpt>,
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
            EventKind::Rejected {
                files,
                diagnostic,
                excerpt,
            } => {
                let file = excerpt
                    .as_ref()
                    .and_then(|e| e.file.file_name())
                    .map(|name| name.to_string_lossy().into_owned())
                    .or_else(|| files.first().cloned())
                    .unwrap_or_else(|| "definition".into());
                eprintln!(
                    "{time}   Rejected {}  {}",
                    printable(&file),
                    printable(&diagnostic)
                );
                if let Some(excerpt) = excerpt {
                    excerpt.show();
                }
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

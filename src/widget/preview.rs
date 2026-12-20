use crate::terminal::{self, printable, value};
use anyhow::Result;
use pleat::{Failure, Outcome, Snapshot, Standalone, Widget};
use std::{
    fs, io,
    path::{Path, PathBuf},
};

fn palette() -> PathBuf {
    pleat::xdg("XDG_STATE_HOME", ".local/state").join("omarchy/current/theme/colors.toml")
}

fn display_file(manifest: &Path, path: &Path) -> String {
    let relative = manifest
        .parent()
        .and_then(|dir| path.strip_prefix(dir).ok());
    printable(&terminal::path(relative.unwrap_or(path)))
}

fn files(manifest: &Standalone, snapshot: &Snapshot, include_theme: bool) -> String {
    let theme = palette();
    snapshot
        .watch
        .iter()
        .filter(|p| (include_theme || **p != theme) && p.is_file())
        .map(|p| display_file(&manifest.definition.path, p))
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
    file: PathBuf,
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
        files: Vec<PathBuf>,
        recovered: bool,
        changed: bool,
    },
    Rejected {
        files: Vec<PathBuf>,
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
    fn show(self, manifest: &Path) {
        let time = printable(&self.time);
        let revision = self.revision;
        let message = match self.kind {
            EventKind::Ready => "Ready".to_owned(),
            EventKind::Accepted {
                files,
                recovered,
                changed,
            } => {
                // Directory watches let a missing dependency recover. They
                // also fire on unrelated changes in those directories.
                let files: Vec<_> = files.iter().filter(|p| !p.is_dir()).collect();
                if files.is_empty() && !changed && !recovered {
                    return;
                }
                let action = if recovered {
                    "Recovered"
                } else if !changed {
                    "Unchanged"
                } else if files
                    .iter()
                    .any(|f| f.extension().is_some_and(|s| s == "qml"))
                {
                    "Changed"
                } else {
                    "Accepted"
                };
                let names = if files.is_empty() {
                    "definition".to_owned()
                } else {
                    files
                        .iter()
                        .map(|p| display_file(manifest, p))
                        .collect::<Vec<_>>()
                        .join(", ")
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
                    .map(|e| &e.file)
                    .or_else(|| files.iter().find(|path| !path.is_dir()))
                    .and_then(|path| path.file_name())
                    .map(|name| name.to_string_lossy().into_owned())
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
                Ok(event) => event.show(manifest),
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
            if let Some((url, pos)) = line.split_once('[')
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
fn component_file(dir: &Path, file: &str) -> Option<PathBuf> {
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
    let path = PathBuf::from(OsString::from_vec(decoded));
    if path.extension()? != "qml" {
        return None;
    }
    // Qt can report a file outside the package. Match the asset version
    // before quoting it, including when another save raced the warning.
    if let Some((_, version)) = file.split_once("?v=") {
        return (pleat::asset_version(&path)? == version).then_some(path);
    }
    let path = path.canonicalize().ok()?;
    path.starts_with(dir.canonicalize().ok()?).then_some(path)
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn external_excerpts_must_match_the_version_quickshell_loaded() {
        let dir = tempfile::tempdir().unwrap();
        let package = dir.path().join("note");
        fs::create_dir(&package).unwrap();
        let source = dir.path().join("Panel #1.qml");
        fs::write(&source, "invalid").unwrap();
        let url = pleat::file_url(&source);
        let file = url.strip_prefix("file://").unwrap();
        assert_eq!(component_file(&package, file), None);
        let file = format!("{file}?v={}", pleat::asset_version(&source).unwrap());
        assert_eq!(component_file(&package, &file).as_ref(), Some(&source));
        fs::rename(&source, dir.path().join("previous")).unwrap();
        fs::write(&source, "edited").unwrap();
        assert_eq!(component_file(&package, &file), None);
    }
}

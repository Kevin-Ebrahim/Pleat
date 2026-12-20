use crate::terminal::{self, printable, value};
use anyhow::Result;
use pleat::{Excerpt, Failure, Outcome, Snapshot, Standalone, Widget};
use std::{
    fs,
    io::{self, BufRead, BufReader, Write},
    os::{
        fd::AsFd,
        unix::{
            fs::PermissionsExt,
            net::{UnixListener, UnixStream},
        },
    },
    path::{Path, PathBuf},
};

fn display_file(manifest: &Path, path: &Path) -> String {
    let relative = manifest
        .parent()
        .and_then(|dir| path.strip_prefix(dir).ok());
    printable(&terminal::path(relative.unwrap_or(path)))
}

fn files(manifest: &Standalone, watching: bool) -> String {
    let file = &manifest.definition.path;
    let mut names = vec![display_file(file, file)];
    for (asset, available) in &manifest.assets {
        let mut name = display_file(file, asset);
        if !available {
            name.push_str(" (optional icon missing)");
        }
        names.push(name);
    }
    if watching && let Some(theme) = &manifest.palette_file {
        names.push(display_file(file, theme));
    }
    names.join(", ")
}

pub fn intro(manifest: &Standalone, widget: &Widget, overrides: &[String]) {
    let name = manifest
        .definition
        .metadata
        .as_ref()
        .and_then(|meta| meta.get("name"))
        .map(value)
        .unwrap_or_else(|| manifest.id.clone());
    let theme = if manifest.palette_file.is_some() {
        "Omarchy"
    } else {
        "Pleat defaults"
    };
    println!(
        "Previewing {name}\n\n  Type       {}\n  Theme      {theme}\n  Watching   {}\n",
        manifest.definition.kind,
        files(manifest, true)
    );
    show_overrides(overrides);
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

pub fn check(manifest: &Standalone, widget: &Widget, overrides: &[String]) {
    super::lookup::describe(&manifest.id, &manifest.definition);
    show_overrides(overrides);
    println!("Files        {}", files(manifest, false));
    for (field, args) in widget.commands() {
        println!("  {field:<14} {args}")
    }
    println!("Definition valid. Commands and QML have not run and can still fail at runtime.");
}

fn show_excerpt(excerpt: &Excerpt) {
    eprintln!("  {} │ {}", excerpt.line, excerpt.text.escape_debug());
}

fn diagnostic(problem: &pleat::LayoutError) -> String {
    let mut text = terminal::diagnostic(problem);
    if let Some(setting) = problem.rejected_setting()
        && let Some(spec) = &setting.spec
    {
        text.push_str(&format!(
            ". Expected {}, default {}",
            terminal::constraints(spec),
            value(&spec["default"])
        ));
    }
    text
}

// Private preview fields travel with the accepted snapshot, never in
// public widget check JSON. Only activities load eagerly.
pub fn report(snapshot: &Snapshot) -> Result<String> {
    #[derive(serde::Serialize)]
    struct Report<'a> {
        #[serde(flatten)]
        snapshot: &'a Snapshot<'a>,
        diagnostic: Option<String>,
        activity: Option<&'a str>,
        popup: Option<&'a str>,
        excerpt: Option<&'a Excerpt>,
    }
    let widget = match (&snapshot.outcome, &snapshot.inspection.standalone) {
        (Outcome::Config(config), Some(input)) => config.widget(&input.id),
        _ => None,
    };
    Ok(serde_json::to_string(&Report {
        snapshot,
        diagnostic: snapshot.inspection.errors.first().map(diagnostic),
        activity: widget.and_then(Widget::activity_qml),
        popup: widget.and_then(Widget::popup_qml),
        excerpt: snapshot.inspection.excerpt.as_ref(),
    })?)
}

pub fn rejection(snapshot: &Snapshot) {
    let report = &snapshot.inspection;
    let problem = &report.errors[0];
    terminal::print_error(&diagnostic(problem));
    if let Some(excerpt) = &report.excerpt {
        show_excerpt(excerpt);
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
        url: String,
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
            EventKind::LoadFailed { file, reason, url } => {
                eprintln!(
                    "{time}   Could not load {}, revision {revision}",
                    printable(&file)
                );
                if let Some(reason) = reason {
                    eprintln!("           {}", printable(&reason));
                    // Qt may display decoded spaces in the filename. Match
                    // the version on the diagnostic, then use the original URL.
                    if let Some((_, version)) = url.split_once("?v=")
                        && let Some((_, position)) = reason.split_once(&format!("?v={version}:"))
                        && let Some((line, _)) = position.split_once(':')
                        && let Ok(n) = line.parse()
                        && let Some(path) = versioned_component(&url)
                    {
                        excerpt(&path, n, Some(version));
                    }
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
                    show_excerpt(&excerpt);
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
    let directory = tempfile::Builder::new()
        .prefix("pleat-")
        .permissions(fs::Permissions::from_mode(0o700))
        .tempdir_in("/tmp")?;
    let path = directory.path().join("preview.sock");
    let listener = UnixListener::bind(&path)?;
    let mut logs = UnixStream::from(io::stdin().as_fd().try_clone_to_owned()?);
    writeln!(logs, "{}", path.display())?;

    let widget = manifest.to_owned();
    std::thread::spawn(move || {
        for connection in listener.incoming() {
            if let Err(error) = connection.and_then(|stream| events(stream, &widget)) {
                eprintln!("Preview feedback interrupted: {error}");
            }
        }
    });
    let mut suppressed = false;
    for line in BufReader::new(logs).split(b'\n') {
        let bytes = line?;
        let line = String::from_utf8_lossy(&bytes);
        let log = line.trim_start();
        if log.starts_with("INFO") || log.starts_with("DEBUG") {
            suppressed = !verbose;
        } else if log.starts_with("WARN") || log.starts_with("ERROR") || log.starts_with("FATAL") {
            suppressed = false;
        }
        if suppressed {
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
                excerpt(&path, n, file.split_once("?v=").map(|(_, version)| version));
            }
        } else {
            eprintln!("Quickshell: {line}")
        }
    }
    Ok(())
}

#[derive(serde::Deserialize)]
#[serde(untagged)]
enum Message {
    Verify { attempt: u64, url: String },
    Feedback(Event),
}

fn events(stream: UnixStream, manifest: &Path) -> io::Result<()> {
    let mut reply = &stream;
    for line in BufReader::new(&stream).lines() {
        match serde_json::from_str::<Message>(&line?) {
            Ok(Message::Verify { attempt, url }) => {
                let current = versioned_component(&url).is_some();
                writeln!(
                    reply,
                    "{}",
                    serde_json::json!({ "attempt": attempt, "current": current })
                )?;
            }
            Ok(Message::Feedback(event)) => event.show(manifest),
            Err(error) => eprintln!("Invalid preview event: {error}"),
        }
    }
    Ok(())
}

fn versioned_component(url: &str) -> Option<PathBuf> {
    let (file, version) = url.strip_prefix("file://")?.split_once("?v=")?;
    let path = decode_path(file)?;
    (pleat::asset_version(&path)? == version).then_some(path)
}

// Quickshell diagnostics carry the versioned file URL. Resolve the whole
// path so a nested panel cannot pick up a namesake in the package root.
fn decode_path(file: &str) -> Option<PathBuf> {
    use std::{ffi::OsString, os::unix::ffi::OsStringExt};
    let mut bytes = file.bytes();
    let mut decoded = Vec::new();
    while let Some(byte) = bytes.next() {
        decoded.push(if byte == b'%' {
            let hex = [bytes.next()?, bytes.next()?];
            u8::from_str_radix(std::str::from_utf8(&hex).ok()?, 16).ok()?
        } else {
            byte
        });
    }
    Some(PathBuf::from(OsString::from_vec(decoded)))
}

fn component_file(dir: &Path, file: &str) -> Option<PathBuf> {
    let path = decode_path(file.split('?').next()?)?;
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

fn excerpt(file: &Path, n: usize, version: Option<&str>) {
    if n > 0
        && file.is_file()
        && let Ok(text) = fs::read_to_string(file)
        && version.is_none_or(|v| pleat::asset_version(file).as_deref() == Some(v))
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

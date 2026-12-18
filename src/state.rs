// Import the INI files written before Pleat set its own Quickshell StateDir.
use anyhow::{Context, Result};
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    env, fs,
    io::{self, Write},
    path::{Path, PathBuf},
    time::SystemTime,
};

fn state_home() -> Result<PathBuf> {
    // Match Quickshell's $BASE even if XDG_STATE_HOME is relative.
    env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| env::home_dir().map(|home| home.join(".local/state")))
        .context("missing state directory")
}

pub fn migrate() -> Result<()> {
    let base = state_home()?;
    import(&base)
        .with_context(|| format!("could not migrate widget state under {}", base.display()))
}

struct Candidate {
    path: PathBuf,
    modified: SystemTime,
    contents: String,
}

fn import(base: &Path) -> Result<()> {
    let root = base.join("pleat");
    let marker = root.join(".migrated-by-shell");
    if marker.try_exists()? {
        return Ok(());
    }

    let legacy = base.join("quickshell/by-shell");
    let mut scan = Scan::default();
    if let Some(shells) = scan.read(fs::read_dir(&legacy), None)? {
        for shell in shells {
            let Some(shell) = scan.read(shell, None)? else {
                continue;
            };
            if scan
                .read(shell.file_type(), None)?
                .is_some_and(|kind| kind.is_dir())
            {
                scan.shell(&shell.path())?;
            }
        }
    }
    let incomplete = scan.unknown_shell || !scan.unreadable.is_empty();
    for (relative, candidates) in scan.copies {
        // While another file is inaccessible, remember even destinations
        // that already existed. A retry must respect later user deletions.
        let receipt = root.join(".imported").join(&relative);
        if receipt.try_exists()? {
            continue;
        }
        let dest = root.join(relative);
        let chosen = candidates
            .iter()
            .min_by_key(|c| (std::cmp::Reverse(c.modified), &c.path))
            .unwrap();
        // Every legacy copy for a destination has the same filename.
        // An inaccessible directory could contain any of them.
        let deferred =
            scan.unknown_shell || scan.unreadable.contains(chosen.path.file_name().unwrap());
        if deferred && !dest.try_exists()? {
            continue;
        }
        if !deferred
            && create(&dest, &chosen.contents)?
            && candidates.iter().any(|c| c.contents != chosen.contents)
        {
            eprintln!(
                "pleat: conflicting copies of {}, imported {} (newest, then first shell ID)",
                dest.display(),
                chosen.path.display()
            );
        }
        if incomplete {
            create(&receipt, "")?;
        }
    }
    if incomplete {
        eprintln!(
            "pleat: permission denied reading legacy widget settings, will retry on next launch"
        );
    } else {
        create(&marker, "")?;
    }
    Ok(())
}

#[derive(Default)]
struct Scan {
    copies: BTreeMap<PathBuf, Vec<Candidate>>,
    unknown_shell: bool,
    unreadable: BTreeSet<std::ffi::OsString>,
}

impl Scan {
    fn read<T>(&mut self, result: io::Result<T>, file: Option<&Path>) -> io::Result<Option<T>> {
        match result {
            Ok(value) => Ok(Some(value)),
            Err(e) if e.kind() == io::ErrorKind::PermissionDenied => {
                if let Some(name) = file.and_then(Path::file_name) {
                    self.unreadable.insert(name.to_owned());
                } else {
                    self.unknown_shell = true;
                }
                Ok(None)
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e),
        }
    }

    fn shell(&mut self, shell: &Path) -> Result<()> {
        let Some(entries) = self.read(fs::read_dir(shell), None)? else {
            return Ok(());
        };
        for entry in entries {
            let Some(entry) = self.read(entry, None)? else {
                continue;
            };
            let path = entry.path();
            let Some(name) = path
                .file_name()
                .and_then(|s| s.to_str())
                .and_then(|s| s.strip_suffix(".ini"))
            else {
                continue;
            };
            if !pleat::valid_widget_id(name) && name != "time-clock-bar.clock" {
                continue;
            }
            let Some(metadata) = self.read(entry.metadata(), Some(&path))? else {
                continue;
            };
            if !metadata.is_file() || metadata.len() > 8_000_000 {
                continue;
            }
            let Some(bytes) = self.read(fs::read(&path), Some(&path))? else {
                continue;
            };
            let Ok(input) = String::from_utf8(bytes) else {
                continue;
            };
            if let Some((dest, contents)) = extract(name, &input) {
                self.copies.entry(dest).or_default().push(Candidate {
                    path,
                    modified: metadata.modified()?,
                    contents,
                });
            }
        }
        Ok(())
    }
}

fn create(path: &Path, contents: &str) -> Result<bool> {
    if path.try_exists()? {
        return Ok(false);
    }
    let parent = path.parent().context("missing state directory")?;
    fs::create_dir_all(parent)?;
    let mut file = tempfile::NamedTempFile::new_in(parent)?;
    file.write_all(contents.as_bytes())?;
    match file.persist_noclobber(path) {
        Ok(_) => Ok(true),
        Err(e) if e.error.kind() == io::ErrorKind::AlreadyExists => Ok(false),
        Err(e) => Err(e.into()),
    }
}

fn extract(name: &str, input: &str) -> Option<(PathBuf, String)> {
    let mut lines = input.lines();
    if lines.next()? != "[General]" {
        return None;
    }
    let mut fields = BTreeMap::new();
    for line in lines
        .take_while(|line| !line.starts_with('['))
        .filter(|line| !line.is_empty())
    {
        let (key, value) = line.split_once('=')?;
        if fields.insert(key, value).is_some() {
            return None;
        }
    }
    let boolean = |key| matches!(fields.get(key), Some(&"true" | &"false"));
    let integer = |key| fields.get(key).and_then(|s| s.parse::<i32>().ok());
    let timestamp = |key| {
        fields
            .get(key)
            .is_some_and(|s| s.parse::<f64>().is_ok_and(|n| n.is_finite() && n >= 0.0))
    };
    // Preserve Qt's escaping. In particular, never import the old serialized
    // widget spec alongside a time session.
    let settings = |source: &str, id: &str, keys: &[&str]| {
        if !pleat::valid_widget_id(id) && !(source == "clock" && id == "bar.clock") {
            return None;
        }
        let mut contents = String::from("[General]\n");
        for key in keys {
            contents.push_str(&format!("{key}={}\n", fields.get(key)?));
        }
        Some((Path::new(source).join(format!("{id}.ini")), contents))
    };

    if name == "media-queue" && boolean("swipeSeen") {
        return settings("", name, &["swipeSeen"]);
    }
    if let Some(id) = name.strip_suffix("-brightness")
        && boolean("remember")
        && integer("idleMinutes")? >= 0
        && ["ac", "battery", "restore"]
            .iter()
            .all(|k| integer(k).is_some_and(|n| n >= -1))
    {
        return settings(
            "brightness",
            id,
            &[
                "remember",
                "idleMinutes",
                "device",
                "ac",
                "battery",
                "restore",
            ],
        );
    }
    // Night Light used just the widget ID as its filename.
    if boolean("daily")
        && boolean("manualOn")
        && timestamp("pauseUntil")
        && timestamp("overrideUntil")
        && (0..1440).contains(&integer("start")?)
        && (0..1440).contains(&integer("end")?)
        && integer("temperature")? >= 0
    {
        return settings(
            "night-light",
            name,
            &[
                "daily",
                "start",
                "end",
                "temperature",
                "pauseUntil",
                "overrideUntil",
                "manualOn",
            ],
        );
    }
    if let Some(id) = name.strip_prefix("notifications-") {
        let seen = json_setting(fields.get("seen")?)?;
        if seen["time"].is_number()
            && seen["keys"]
                .as_array()
                .is_some_and(|keys| keys.iter().all(Value::is_string))
        {
            return settings("notifications", id, &["seen"]);
        }
    }
    let time = name.strip_prefix("time-")?;
    let session = json_setting(fields.get("session")?)?;
    for source in ["clock", "timer", "stopwatch", "world-clock"] {
        if let Some(id) = time.strip_prefix(source).and_then(|s| s.strip_prefix('-'))
            && valid_session(source, &session)
        {
            return settings(source, id, &["session"]);
        }
    }
    None
}

// QSettings quotes the JSON string because it contains commas.
fn json_setting(raw: &str) -> Option<Value> {
    let text: String = serde_json::from_str(raw).ok()?;
    serde_json::from_str(&text).ok()
}

fn valid_session(source: &str, session: &Value) -> bool {
    let number = |key: &str| session[key].as_f64().is_some_and(|n| n >= 0.0);
    match source {
        "clock" => session["zone"].is_string() && session["swappedFor"].is_string(),
        "timer" => ["preset", "total", "deadline", "remaining"]
            .into_iter()
            .all(number),
        "stopwatch" => {
            number("started")
                && number("elapsed")
                && session["laps"]
                    .as_array()
                    .is_some_and(|laps| laps.iter().all(Value::is_number))
        }
        "world-clock" => {
            session["defaults"].is_string()
                && session["home"].is_string()
                && session["cities"]
                    .as_array()
                    .is_some_and(|cities| cities.iter().all(Value::is_string))
        }
        _ => false,
    }
}

// Lock the directory because replacing the INI file changes its inode.
// Only the bar that commits the expiry may announce it.
pub fn save_timer(id: &str, expected: &str, next: &str) -> Result<std::process::ExitCode> {
    use std::process::ExitCode;
    anyhow::ensure!(pleat::valid_widget_id(id), "invalid timer ID");
    let next_session: Value = serde_json::from_str(next)?;
    anyhow::ensure!(valid_session("timer", &next_session), "invalid timer");
    // Follow the entry point's StateDir without moving Omarchy's theme or
    // redirecting every program started by the widget to a new XDG home.
    let root = if env::var("PLEAT_WIDGET_PREVIEW").as_deref() == Ok("1") {
        "pleat-preview"
    } else {
        "pleat"
    };
    let dir = state_home()?.join(root).join("timer");
    fs::create_dir_all(&dir)?;
    let lock = fs::File::open(&dir)?;
    lock.lock()?;
    let path = dir.join(format!("{id}.ini"));
    // Match TimerState.restore: unreadable data is an error, but a
    // malformed session has the same initial state as a missing one.
    let current = match fs::read(&path) {
        Ok(bytes) => std::str::from_utf8(&bytes)
            .ok()
            .and_then(|ini| {
                ini.lines()
                    .find_map(|line| line.strip_prefix("session=").and_then(json_setting))
            })
            .filter(|session| valid_session("timer", session))
            .unwrap_or(Value::Null),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Value::Null,
        Err(e) => return Err(e.into()),
    };
    if current != serde_json::from_str::<Value>(expected)? {
        println!("{current}");
        return Ok(ExitCode::from(2));
    }
    let mut file = tempfile::NamedTempFile::new_in(&dir)?;
    writeln!(file, "[General]\nsession={}", serde_json::to_string(next)?)?;
    file.persist(path)?;
    Ok(ExitCode::SUCCESS)
}

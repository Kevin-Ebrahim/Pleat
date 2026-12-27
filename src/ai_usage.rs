//! Incremental, read-only Codex rollout accounting. Never send session text to the shell.
mod cache;

use jiff::{Span, Timestamp, civil::Date, tz::TimeZone};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{BTreeMap, HashMap},
    env, fs,
    io::{self, BufRead, BufReader, Read, Seek, SeekFrom, Write},
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    thread,
    time::Duration,
};

#[derive(Clone, Copy, Default, Deserialize)]
struct Tokens {
    input_tokens: u64,
    #[serde(default)]
    cached_input_tokens: u64,
    output_tokens: u64,
}

#[derive(Default, Serialize, Deserialize)]
struct Day {
    input: u64,
    cached: u64,
    output: u64,
    #[serde(skip)]
    sessions: usize,
    models: BTreeMap<String, Model>,
}

#[derive(Default, Serialize, Deserialize)]
struct Model {
    turns: usize,
    tokens: u64,
}

impl Day {
    fn merge(&mut self, other: &Self) {
        self.sessions += 1;
        self.input += other.input;
        self.cached += other.cached;
        self.output += other.output;
        for (name, usage) in &other.models {
            let model = self.models.entry(name.clone()).or_default();
            model.turns += usage.turns;
            model.tokens += usage.tokens;
        }
    }

    fn report(&self, date: Date) -> Value {
        let mut models: Vec<_> = self.models.iter().collect();
        models.sort_by_key(|(_, m)| std::cmp::Reverse(m.tokens));
        let turns: usize = models.iter().map(|(_, m)| m.turns).sum();
        let rows: Vec<_> = models
            .into_iter()
            .map(|(name, m)| json!({"name":name,"turns":m.turns,"tokens":m.tokens}))
            .collect();
        json!({"date":date.to_string(), "input":self.input, "cached":self.cached,
            "output":self.output, "tokens":self.input+self.output, "sessions":self.sessions,
            "turns":turns, "models":rows})
    }
}

#[derive(Clone, Copy, Default, PartialEq)]
struct Revision {
    identity: (u64, u64),
    len: u64,
    modified: (i64, i64),
    changed: (i64, i64),
}

impl From<&fs::Metadata> for Revision {
    fn from(m: &fs::Metadata) -> Self {
        Self {
            identity: (m.dev(), m.ino()),
            len: m.len(),
            modified: (m.mtime(), m.mtime_nsec()),
            changed: (m.ctime(), m.ctime_nsec()),
        }
    }
}

#[derive(Default)]
struct Session {
    revision: Revision,
    offset: u64,
    previous: Tokens,
    awaiting_task: bool,
    model: String,
    turn: String,
    counted: Option<(Date, String)>,
    restored: bool,
    summary: Summary,
}

#[derive(Serialize, Deserialize)]
struct QuotaWindow {
    minutes: u64,
    reset: i64,
    left: f64,
}

#[derive(Default, Serialize, Deserialize)]
struct Summary {
    days: BTreeMap<Date, Day>,
    limits: Option<(Timestamp, Vec<QuotaWindow>)>,
}

impl Session {
    fn record(&mut self, line: &[u8], zone: &TimeZone, first: Date) {
        let Ok(row) = serde_json::from_slice::<Value>(line) else {
            return;
        };
        let p = &row["payload"];
        if row["type"] == "session_meta" {
            self.awaiting_task =
                p["source"]["subagent"].is_object() || p["source"]["subagent"].is_string();
            return;
        }
        if row["type"] == "event_msg" && p["type"] == "task_started" {
            self.awaiting_task = false;
            return;
        }
        if row["type"] == "turn_context" {
            self.model = p["model"].as_str().unwrap_or("Unknown").to_owned();
            self.turn = p["turn_id"].as_str().unwrap_or_default().to_owned();
            return;
        }
        if row["type"] != "event_msg" || p["type"] != "token_count" {
            return;
        }
        let Some(at) = row["timestamp"]
            .as_str()
            .and_then(|s| s.parse::<Timestamp>().ok())
        else {
            return;
        };
        // Before its first task, a subagent can replay the parent's context
        // and usage. Keep the counter baseline, but no turn, tokens or quota.
        if self.awaiting_task {
            if let Ok(baseline) = Tokens::deserialize(&p["info"]["total_token_usage"]) {
                self.previous = baseline;
            }
            return;
        }
        let limits = &p["rate_limits"];
        if limits["limit_id"].is_null() || limits["limit_id"] == "codex" {
            let windows: Vec<_> = ["primary", "secondary"]
                .iter()
                .filter_map(|key| {
                    let w = &limits[*key];
                    let minutes = w["window_minutes"].as_u64()?;
                    let reset = w["resets_at"].as_i64()?;
                    let left = (100.0 - w["used_percent"].as_f64()?).clamp(0., 100.);
                    Some(QuotaWindow {
                        minutes,
                        reset,
                        left,
                    })
                })
                .collect();
            if !windows.is_empty() {
                self.summary.limits = Some((at, windows));
            }
        }
        let Ok(next) = Tokens::deserialize(&p["info"]["total_token_usage"]) else {
            return;
        };
        // Snapshots are cumulative per session. Rate-limit updates can repeat a snapshot.
        let prev = std::mem::replace(&mut self.previous, next);
        let current = &self.previous;
        // A fork can inherit its parent's cumulative counters. Only its own
        // first completion belongs here, even if the parent started weeks ago.
        let first_sample = (prev.input_tokens == 0 && prev.output_tokens == 0)
            || current.input_tokens < prev.input_tokens
            || current.output_tokens < prev.output_tokens;
        let Tokens {
            input_tokens: input,
            cached_input_tokens: cached,
            output_tokens: output,
        } = if first_sample {
            Tokens::deserialize(&p["info"]["last_token_usage"]).unwrap_or(*current)
        } else {
            Tokens {
                input_tokens: current.input_tokens - prev.input_tokens,
                cached_input_tokens: current
                    .cached_input_tokens
                    .saturating_sub(prev.cached_input_tokens),
                output_tokens: current.output_tokens - prev.output_tokens,
            }
        };
        let date = at.to_zoned(zone.clone()).date();
        if date < first || (input == 0 && output == 0) {
            return;
        }
        let day = self.summary.days.entry(date).or_default();
        day.input += input;
        day.output += output;
        day.cached += cached.min(input);
        let name = if self.model.is_empty() {
            "Unknown"
        } else {
            &self.model
        };
        let model = day.models.entry(name.to_owned()).or_default();
        model.tokens += input + output;
        if self
            .counted
            .as_ref()
            .is_none_or(|(d, id)| *d != date || *id != self.turn)
        {
            model.turns += 1;
            self.counted = Some((date, self.turn.clone()));
        }
    }

    fn update(
        &mut self,
        file: &Path,
        revision: Revision,
        zone: &TimeZone,
        first: Date,
    ) -> io::Result<()> {
        // Only a live parser has the turn context to continue an append.
        // A same-length edit also needs replay, even if the inode survived.
        if revision != self.revision
            && (self.restored
                || revision.identity != self.revision.identity
                || revision.len <= self.revision.len
                || revision.len < self.offset)
        {
            *self = Self::default();
        }
        self.revision = revision;
        self.summary.days.retain(|date, _| *date >= first);
        if revision.len == self.offset {
            return Ok(());
        }
        let mut reader = BufReader::new(fs::File::open(file)?);
        reader.seek(SeekFrom::Start(self.offset))?;
        let mut line = Vec::new();
        loop {
            line.clear();
            let mut n = reader.by_ref().take(256).read_until(b'\n', &mut line)?;
            let prefix = String::from_utf8_lossy(&line);
            let relevant = [
                "token_count",
                "turn_context",
                "session_meta",
                "task_started",
            ]
            .iter()
            .any(|kind| prefix.contains(kind));

            // Discard large tool and message payloads one buffer at a time.
            while !line.ends_with(b"\n") {
                if !relevant {
                    line.clear();
                }
                let read = reader
                    .by_ref()
                    .take(8 * 1024)
                    .read_until(b'\n', &mut line)?;
                if read == 0 {
                    // Leave a partially written event for the next poll.
                    return Ok(());
                }
                n += read;
            }
            if relevant {
                self.record(&line, zone, first);
            }
            self.offset += n as u64;
        }
    }
}

type Sessions = HashMap<PathBuf, Session>;

fn visit(
    dir: &Path,
    depth: usize,
    visit_file: &mut impl FnMut(PathBuf, fs::Metadata) -> io::Result<()>,
) -> io::Result<()> {
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let kind = entry.file_type()?;
        if kind.is_dir() && depth > 0 {
            visit(&entry.path(), depth - 1, visit_file)?;
        } else if kind.is_file() && entry.path().extension().is_some_and(|e| e == "jsonl") {
            visit_file(entry.path(), entry.metadata()?)?;
        }
    }
    Ok(())
}

fn sample(
    home: &Path,
    sessions: &mut Sessions,
    now: Timestamp,
    zone: &TimeZone,
    mut cache: Option<&mut cache::Cache>,
) -> Value {
    let today = now.to_zoned(zone.clone()).date();
    let first = today.checked_sub(Span::new().days(6)).unwrap();
    let mut next = Sessions::new();
    let mut partial = false;
    for (folder, depth) in [("sessions", 3), ("archived_sessions", 0)] {
        let result = visit(&home.join(folder), depth, &mut |path, meta| {
            // A resumed conversation still lives under its original creation date.
            if meta.mtime() < now.as_second() - 8 * 86400 {
                return Ok(());
            }
            let revision = Revision::from(&meta);
            let mut session = sessions.remove(&path).unwrap_or_default();
            if let Some(summary) = cache.as_mut().and_then(|c| c.restore(&path, revision)) {
                session = Session {
                    revision,
                    offset: revision.len,
                    restored: true,
                    summary,
                    ..Session::default()
                };
            } else if session.update(&path, revision, zone, first).is_err() {
                partial = true;
            }
            next.insert(path, session);
            Ok(())
        });
        if result.is_err_and(|e| e.kind() != io::ErrorKind::NotFound) {
            partial = true;
        }
    }
    *sessions = next;
    let mut days = Vec::new();
    for i in 0..7 {
        let date = first.checked_add(Span::new().days(i)).unwrap();
        let mut day = Day::default();
        for s in sessions.values() {
            if let Some(usage) = s.summary.days.get(&date) {
                day.merge(usage);
            }
        }
        days.push(day.report(date));
    }
    let latest = sessions
        .values()
        .filter_map(|s| s.summary.limits.as_ref())
        .max_by_key(|(at, _)| *at);
    let limits: Vec<_> = latest
        .into_iter()
        .flat_map(|(_, windows)| windows)
        .filter(|w| w.reset > now.as_second())
        .collect();
    json!({"days":days,"limits":limits,"partial":partial,"observed":latest.map(|(at,_)|at.as_second())})
}

pub fn stream() -> io::Result<()> {
    let home = env::var_os("CODEX_HOME")
        .filter(|v| !v.is_empty())
        .map(PathBuf::from)
        .or_else(|| env::home_dir().map(|p| p.join(".codex")))
        .ok_or_else(|| io::Error::other("No Codex home"))?;
    let mut sessions = Sessions::new();
    let zone = TimeZone::system();
    let mut runtime = env::var_os("XDG_RUNTIME_DIR");
    loop {
        let now = Timestamp::now();
        let mut cache = runtime
            .take()
            .and_then(|dir| cache::Cache::open(Path::new(&dir), now, &zone));
        let data = sample(&home, &mut sessions, now, &zone, cache.as_mut());
        if let Some(cache) = cache {
            let _ = cache.save(&sessions);
        }
        writeln!(io::stdout().lock(), "{data}")?;
        thread::sleep(Duration::from_secs(30));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn count(at: &str, input: u64, output: u64) -> Value {
        json!({"timestamp":at,"type":"event_msg","payload":{"type":"token_count","info":{
            "total_token_usage":{"input_tokens":input,"cached_input_tokens":input/2,"output_tokens":output}
        }}})
    }

    #[test]
    fn inherited_snapshot_is_only_a_baseline_for_the_child() {
        let home = tempfile::tempdir().unwrap();
        let dir = home.path().join("sessions");
        fs::create_dir(&dir).unwrap();
        let at = "2026-01-01T09:00:00Z";
        let mut sessions = Sessions::new();
        let mut read = || {
            sample(
                home.path(),
                &mut sessions,
                at.parse().unwrap(),
                &TimeZone::UTC,
                None,
            )["days"][6]
                .clone()
        };
        let parent = json!({"type":"turn_context","payload":{"turn_id":"parent","model":"large"}});
        let mut snapshot = count(at, 120, 30);
        snapshot["payload"]["info"]["last_token_usage"] =
            json!({"input_tokens":40,"output_tokens":10});
        let mut original = fs::File::create(dir.join("parent.jsonl")).unwrap();
        writeln!(original, "{parent}\n{}\n{snapshot}", count(at, 80, 20)).unwrap();
        let mut child = fs::File::create(dir.join("child.jsonl")).unwrap();
        let meta =
            json!({"type":"session_meta","payload":{"source":{"subagent":{"other":"review"}}}});
        writeln!(child, "{meta}\n{parent}\n{snapshot}").unwrap();
        let before = read();
        let start = json!({"type":"event_msg","payload":{"type":"task_started","turn_id":"child"}});
        let context = json!({"type":"turn_context","payload":{"turn_id":"child","model":"small"}});
        writeln!(child, "{start}\n{context}\n{}", count(at, 145, 35)).unwrap();
        let after = read();
        assert_eq!(after["tokens"], 180);
        assert_eq!(after["turns"], 2);
        assert_eq!(before["sessions"], 1);
        assert_eq!(after["models"][1]["tokens"], 30);

        // A subagent may also start directly with its own completion.
        writeln!(
            fs::File::create(dir.join("fresh.jsonl")).unwrap(),
            "{meta}\n{start}\n{context}\n{snapshot}"
        )
        .unwrap();
        assert_eq!(read()["tokens"], 230);
    }

    #[test]
    fn forks_repeats_and_local_midnight() {
        let mut s = Session::default();
        let zone = TimeZone::get("Africa/Johannesburg").unwrap();
        let first = "2026-12-16".parse().unwrap();
        let mut record = |e: Value| s.record(e.to_string().as_bytes(), &zone, first);
        record(json!({"type":"turn_context","payload":{"turn_id":"a","model":"small"}}));
        let mut inherited = count("2026-12-16T21:50:00Z", 10100, 2010);
        inherited["payload"]["info"]["last_token_usage"] =
            json!({"input_tokens":100,"cached_input_tokens":50,"output_tokens":10});
        record(inherited.clone());
        record(inherited);
        record(count("2026-12-16T21:55:00Z", 10200, 2020));
        record(json!({"type":"turn_context","payload":{"turn_id":"b","model":"large"}}));
        record(count("2026-12-16T22:02:00Z", 10240, 2030));
        let day = &s.summary.days[&first];
        assert_eq!((day.input, day.cached, day.output), (200, 100, 20));
        assert_eq!(day.models["small"].turns, 1);
        assert_eq!(
            s.summary.days[&first.tomorrow().unwrap()].models["large"].tokens,
            50
        );
    }

    #[test]
    fn tail_resumed_and_archived_sessions_and_expire_limits() {
        let home = tempfile::tempdir().unwrap();
        let dir = home.path().join("sessions/2025/01/01");
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("rollout.jsonl");
        let mut f = fs::File::create(&path).unwrap();
        let at = "2026-01-01T09:00:00Z";
        let now: Timestamp = at.parse().unwrap();
        let mut row = count(at, 30, 2);
        row["payload"]["rate_limits"] = json!({"limit_id":"codex","primary":{
            "window_minutes":10080,"used_percent":37.0,"resets_at":now.as_second()+60}});
        let message = json!({"type":"message","text":"x".repeat(20_000)});
        row["payload"]["padding"] = json!("y".repeat(20_000));
        writeln!(f, "bad line\n{message}\n{row}").unwrap();
        write!(f, "{}", "x".repeat(20_000)).unwrap();
        let mut sessions = Sessions::new();
        let mut read = |time| sample(home.path(), &mut sessions, time, &TimeZone::UTC, None);
        let initial = read(now);
        assert_eq!(initial["days"][6]["tokens"], 32);
        assert_eq!(initial["limits"][0]["left"], 63.);
        // The apparent token count is still part of the unfinished, skipped line.
        writeln!(f, "{}", count(at, 90, 9)).unwrap();
        write!(f, "{}", count(at, 50, 5)).unwrap();
        assert_eq!(read(now)["days"][6]["tokens"], 32);
        writeln!(f).unwrap();
        assert_eq!(read(now)["days"][6]["tokens"], 55);
        let archive = home.path().join("archived_sessions");
        fs::create_dir(&archive).unwrap();
        fs::rename(path, archive.join("rollout.jsonl")).unwrap();
        let moved = read(Timestamp::from_second(now.as_second() + 60).unwrap());
        assert_eq!(moved["days"][6]["sessions"], 1);
        assert_eq!(moved["days"][6]["tokens"], 55);
        assert_eq!(moved["limits"], json!([]));
    }

    #[test]
    fn damaged_quota_cache_falls_back_to_the_log() {
        use std::os::unix::fs::PermissionsExt;
        let home = tempfile::tempdir().unwrap();
        let dir = home.path().join("sessions");
        fs::create_dir(&dir).unwrap();
        fs::set_permissions(home.path(), fs::Permissions::from_mode(0o700)).unwrap();
        let at = "2026-01-01T23:00:00Z";
        let now: Timestamp = at.parse().unwrap();
        let mut row = count(at, 20, 2);
        row["payload"]["rate_limits"] = json!({"primary":{
            "window_minutes":300,"used_percent":10.0,"resets_at":now.as_second()+60}});
        fs::write(dir.join("active.jsonl"), format!("{row}\n")).unwrap();
        let restart = || {
            let mut sessions = Sessions::new();
            let mut cache = cache::Cache::open(home.path(), now, &TimeZone::UTC).unwrap();
            let data = sample(
                home.path(),
                &mut sessions,
                now,
                &TimeZone::UTC,
                Some(&mut cache),
            );
            cache.save(&sessions).unwrap();
            data
        };
        let expected = restart();
        assert_eq!(expected["limits"][0]["left"], 90.);
        let path = home.path().join("pleat-ai-usage-v1.json");
        let original = fs::read_to_string(&path).unwrap();
        let (checksum, original): (String, Value) = serde_json::from_str(&original).unwrap();
        for (field, value, intact) in [
            ("left", json!(19), false),
            ("left", json!(190), true),
            ("left", Value::Null, true),
            ("minutes", json!(0), true),
            ("reset", json!(-1), true),
        ] {
            let mut data = original.clone();
            let summary = data.as_object_mut().unwrap().values_mut().next().unwrap();
            summary["limits"][1][0][field] = value;
            let payload = serde_json::to_vec(&data).unwrap();
            let digest = if intact {
                pleat::sha256_hex(&payload)
            } else {
                checksum.clone()
            };
            fs::write(&path, serde_json::to_vec(&(digest, &data)).unwrap()).unwrap();
            assert_eq!(restart(), expected);
        }
    }

    #[test]
    fn restart_reuses_unchanged_totals_then_replays_a_resumed_turn() {
        use std::os::unix::fs::PermissionsExt;
        let home = tempfile::tempdir().unwrap();
        let dir = home.path().join("sessions");
        fs::create_dir(&dir).unwrap();
        let runtime = tempfile::tempdir().unwrap();
        fs::set_permissions(runtime.path(), fs::Permissions::from_mode(0o700)).unwrap();
        let at = "2026-01-01T23:00:00Z";
        let now: Timestamp = at.parse().unwrap();
        let path = dir.join("private.jsonl");
        let mut file = fs::File::create(&path).unwrap();
        let turn = json!({"type":"turn_context","payload":{"turn_id":"secret","model":"small"}});
        writeln!(file, "{turn}\n{}", count(at, 20, 2)).unwrap();
        let start = |zone: &TimeZone| {
            let mut sessions = Sessions::new();
            let mut cache = cache::Cache::open(runtime.path(), now, zone).unwrap();
            let data = sample(home.path(), &mut sessions, now, zone, Some(&mut cache));
            cache.save(&sessions).unwrap();
            (data, sessions)
        };
        let (cold, _) = start(&TimeZone::UTC);
        let cache_file = runtime.path().join("pleat-ai-usage-v1.json");
        let bytes = fs::read_to_string(&cache_file).unwrap();
        assert!(!bytes.contains("private") && !bytes.contains("secret"));
        fs::write(&cache_file, "{").unwrap();
        assert_eq!(start(&TimeZone::UTC).0, cold);
        let flipped = bytes.replace("\"input\":20", "\"input\":90");
        assert_ne!(flipped, bytes);
        fs::write(&cache_file, flipped).unwrap();
        assert_eq!(start(&TimeZone::UTC).0, cold);
        let (warm, mut sessions) = start(&TimeZone::UTC);
        assert_eq!(warm, cold);
        assert!(sessions[&path].restored);
        writeln!(file, "{}", count(at, 40, 4)).unwrap();
        let updated = sample(home.path(), &mut sessions, now, &TimeZone::UTC, None);
        assert_eq!(updated["days"][6]["tokens"], 44);
        assert_eq!(updated["days"][6]["turns"], 1);
        assert_eq!(updated["days"][6]["models"][0]["name"], "small");
        let (changed, sessions) = start(&TimeZone::UTC);
        assert!(!sessions[&path].restored);
        assert_eq!(updated, changed);
        // A log can be rewritten without changing its length.
        let (_, mut live) = start(&TimeZone::UTC);
        let replacement = format!("{turn}\n{}\n{}\n", count(at, 20, 2), count(at, 60, 4));
        assert_eq!(file.metadata().unwrap().len(), replacement.len() as u64);
        fs::write(&path, replacement).unwrap();
        // Force a distinct timestamp even on filesystems with coarse clocks.
        file.set_modified(std::time::UNIX_EPOCH + Duration::from_secs(now.as_second() as u64))
            .unwrap();
        let rewritten = sample(home.path(), &mut live, now, &TimeZone::UTC, None);
        assert_eq!(rewritten["days"][6]["tokens"], 64);
        assert!(!start(&TimeZone::get("Africa/Johannesburg").unwrap()).1[&path].restored);
        fs::remove_file(path).unwrap();
        assert_eq!(start(&TimeZone::UTC).0["days"][6]["tokens"], 0);
    }
}

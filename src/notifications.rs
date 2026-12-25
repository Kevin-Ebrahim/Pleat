// Omarchy owns both stores. Project only display fields into the open panel.
// Never forward sender-supplied commands, rawBody, images or action data.
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{
    collections::HashSet,
    env, fs, io,
    path::Path,
    process::ExitCode,
    time::{SystemTime, UNIX_EPOCH},
};

const PANEL_LIMIT: usize = 20;

pub fn print_feed(metadata: bool) -> Result<ExitCode> {
    let dir = env::home_dir()
        .context("Missing home directory")?
        .join(".local/state/omarchy/notifications");
    let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs_f64();
    println!("{}", serde_json::to_string(&feed(&dir, now, metadata)?)?);
    Ok(ExitCode::SUCCESS)
}

fn read(path: &Path) -> Result<Option<Value>> {
    let info = match path.symlink_metadata() {
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(None),
        result => result?,
    };
    ensure!(
        info.is_file() && info.len() <= 8_000_000,
        "Invalid notification file"
    );
    if info.len() == 0 {
        return Ok(None);
    }
    Ok(Some(serde_json::from_slice(&fs::read(path)?)?))
}

fn project(row: &Value, key: &str, time: u64, live: bool, metadata: bool) -> Value {
    if metadata {
        return json!({"key": key, "time": time, "live": live});
    }
    let text = |field: &str, limit| {
        row[field]
            .as_str()
            .unwrap_or_default()
            .trim()
            .chars()
            .take(limit)
            .collect::<String>()
    };
    json!({
        "key": key, "time": time, "live": live,
        "app": text("app", 100), "summary": text("summary", 500),
        "body": text("body", 4096), "urgent": row["urgency"] == 2,
    })
}

fn feed(dir: &Path, now: f64, metadata: bool) -> Result<Value> {
    let mut rows = Vec::new();
    let mut modern = false;
    let mut expiry = f64::INFINITY;
    for (file, live) in [("live.json", true), ("history.json", false)] {
        let Some(stored) = read(&dir.join(file))? else {
            continue;
        };
        modern = true;
        for row in stored
            .as_array()
            .context("Invalid notification list")?
            .iter()
            .take(100)
        {
            let (Some(key), Some(ts)) = (row["key"].as_str(), row["ts"].as_f64()) else {
                continue;
            };
            if key.is_empty() || key.len() > 120 || ts <= 0.0 {
                continue;
            }
            if !live {
                let Some(closed) = row["closed_ts"].as_f64() else {
                    continue;
                };
                if closed <= now - 86400.0 {
                    continue;
                }
                expiry = expiry.min(closed + 86400.);
            }
            rows.push(project(row, key, (ts * 1000.) as u64, live, metadata));
        }
    }
    // Older shell plugins store one file per popup and move it into history
    // on dismissal. Empty files from a later installation can coexist.
    if !modern {
        for (path, live) in [(dir.to_owned(), true), (dir.join("history"), false)] {
            let entries = match fs::read_dir(&path) {
                Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
                result => result?,
            };
            let mut candidates = Vec::new();
            for entry in entries {
                let name = entry?.file_name();
                let Some(key) = name.to_str().and_then(|s| s.strip_suffix(".json")) else {
                    continue;
                };
                let Some((time, id)) = key.split_once('-') else {
                    continue;
                };
                let (Ok(time), Ok(_)) = (time.parse::<u64>(), id.parse::<u32>()) else {
                    continue;
                };
                candidates.push((time, key.to_owned()));
            }
            // Keys are unique within a directory. No older entry can displace
            // its twenty valid neighbours, even after merging live and history.
            candidates.sort_by_key(|(time, _)| std::cmp::Reverse(*time));
            rows.extend(
                candidates
                    .into_iter()
                    .filter_map(|(time, key)| {
                        let row = read(&path.join(format!("{key}.json"))).ok()??;
                        row.is_object()
                            .then(|| project(&row, &key, time, live, metadata))
                    })
                    .take(PANEL_LIMIT),
            );
        }
    }
    rows.sort_by_key(|r| std::cmp::Reverse(r["time"].as_u64()));
    let mut seen = HashSet::new();
    rows.retain(|r| seen.insert(r["key"].as_str().unwrap().to_owned()));
    // A sticky popup can outlive the twenty newest messages.
    let has_live = rows.iter().any(|row| row["live"] == true);
    rows.truncate(PANEL_LIMIT);
    let mut result = json!({"items": rows, "hasLive": has_live});
    if expiry.is_finite() {
        result["expiresAt"] = json!((expiry * 1000.).ceil() as u64);
    }
    Ok(result)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn current_store_deduplicates_and_respects_history_retention() {
        let home = tempfile::tempdir().unwrap();
        let dir = home.path();
        fs::write(
            dir.join("live.json"),
            r#"[{"key":"a","ts":99999,"summary":"Live","execArgv":"private"}]"#,
        )
        .unwrap();
        fs::write(
            dir.join("history.json"),
            r#"[
            {"key":"a","ts":99999,"closed_ts":100000,"summary":"Duplicate"},
            {"key":"b","ts":10,"closed_ts":10000},
            {"key":"c","ts":88888,"closed_ts":99997,"body":"[redacted]","rawBody":"private"}
        ]"#,
        )
        .unwrap();
        let data = feed(dir, 100000., false).unwrap();
        assert_eq!(data["hasLive"], true);
        let rows = data["items"].as_array().unwrap();
        assert_eq!(rows.len(), 2);
        let metadata = feed(dir, 100000., true).unwrap();
        assert_eq!(data["expiresAt"], 186397000);
        assert_eq!(metadata["expiresAt"], data["expiresAt"]);
        assert_eq!(
            metadata["items"][0],
            json!({"key":"a","time":99999000,"live":true})
        );
        assert_eq!(rows[0]["summary"], "Live");
        assert_eq!(rows[1]["body"], "[redacted]");
        assert!(!serde_json::to_string(&rows).unwrap().contains("private"));
    }

    #[test]
    fn feed_keeps_the_twenty_newest_notifications() {
        let home = tempfile::tempdir().unwrap();
        fs::write(home.path().join("live.json"), r#"[{"key":"old","ts":1}]"#).unwrap();
        let entries: Vec<_> = (1..=21)
            .map(|i| json!({"key": i.to_string(), "ts": i, "closed_ts": 99999}))
            .collect();
        fs::write(
            home.path().join("history.json"),
            serde_json::to_vec(&entries).unwrap(),
        )
        .unwrap();
        let data = feed(home.path(), 100000., false).unwrap();
        assert_eq!(data["hasLive"], true);
        let rows = data["items"].as_array().unwrap();
        assert_eq!(rows.len(), 20);
        assert_eq!(rows[0]["key"], "21");
        assert_eq!(rows[19]["key"], "2");
    }

    #[test]
    fn legacy_panel_fills_past_invalid_files_and_keeps_older_live_state() {
        let home = tempfile::tempdir().unwrap();
        let dir = home.path();
        let history = dir.join("history");
        fs::create_dir(&history).unwrap();
        for time in 2..=22 {
            fs::write(history.join(format!("{time}-1.json")), "{}").unwrap();
        }
        fs::write(history.join("24-1.json"), "{").unwrap();
        fs::write(history.join("23-1.json"), "[]").unwrap();
        fs::write(dir.join("1-1.json"), "{}").unwrap();
        let data = feed(dir, 100000., true).unwrap();
        let rows = data["items"].as_array().unwrap();
        assert_eq!(rows.len(), 20);
        assert_eq!(rows[19]["key"], "3-1");
        assert!(rows.iter().all(|row| row["live"] == false));
        assert_eq!(data["hasLive"], true);

        fs::write(dir.join("22-1.json"), r#"{"summary":"Live"}"#).unwrap();
        let data = feed(dir, 100000., false).unwrap();
        assert_eq!(data["items"][0]["summary"], "Live");
        assert_eq!(data["items"][19]["key"], "3-1");
    }

    #[test]
    fn legacy_files_are_read_only_until_a_modern_store_exists() {
        let home = tempfile::tempdir().unwrap();
        let dir = home.path();
        fs::create_dir(dir.join("history")).unwrap();
        fs::write(dir.join("history.json"), "").unwrap();
        fs::write(dir.join("history/1000-1.json"), r#"{"summary":"Older"}"#).unwrap();
        fs::write(dir.join("2000-2.json"), r#"{"summary":"Newer"}"#).unwrap();
        fs::write(dir.join("3000-3.json"), "{").unwrap();
        let data = feed(dir, 100000., false).unwrap();
        assert_eq!(data["hasLive"], true);
        let rows = data["items"].as_array().unwrap();
        assert_eq!(rows.len(), 2);
        assert_eq!(rows[0]["live"], true);
        assert_eq!(rows[1]["summary"], "Older");
        fs::write(dir.join("history.json"), "[]").unwrap();
        assert_eq!(
            feed(dir, 100000., false).unwrap(),
            json!({"items": [], "hasLive": false})
        );
    }
}

use anyhow::Result;
use serde_json::Value;
use std::process::{Command, ExitCode};

pub fn print_queue() -> Result<ExitCode> {
    let output = Command::new("sonora").args(["queue", "--json"]).output()?;
    if !output.status.success() {
        return Ok(ExitCode::FAILURE);
    }
    let mut queue: Value = serde_json::from_slice(&output.stdout)?;
    let images = pleat::xdg("XDG_CACHE_HOME", ".cache").join("sonora/images");
    // Sonora keys its image cache by the SHA-256 of the exact URL, including
    // any query string. Keep the original in case the file is evicted.
    if let Some(rows) = queue.get_mut("upcoming").and_then(Value::as_array_mut) {
        for row in rows {
            let Some(entry) = row.as_object_mut() else {
                continue;
            };
            entry.remove("cachedCover");
            let Some(url) = entry.get("track").and_then(|t| t["cover"].as_str()) else {
                continue;
            };
            if url.starts_with("https://") {
                let path = images.join(pleat::sha256_hex(url.as_bytes()));
                if path.is_file() {
                    entry.insert("cachedCover".into(), pleat::file_url(&path).into());
                }
            }
        }
    }
    println!("{queue}");
    Ok(ExitCode::SUCCESS)
}

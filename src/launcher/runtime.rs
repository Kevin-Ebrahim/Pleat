use super::Installation;
use crate::terminal::{constraints, path, value};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::{
    io::Read,
    path::{Path, PathBuf},
    process::{Command, ExitCode, Stdio},
    thread,
    time::{Duration, Instant},
};

const LIMIT: Duration = Duration::from_secs(4);

// Drain stdout concurrently: an IPC reply can exceed a pipe buffer.
fn reply(mut cmd: Command, deadline: Instant) -> Result<String> {
    let mut child = cmd.stdout(Stdio::piped()).stderr(Stdio::piped()).spawn()?;
    let drain = |mut pipe: Box<dyn Read + Send>| {
        thread::spawn(move || {
            let mut text = String::new();
            pipe.read_to_string(&mut text).map(|_| text)
        })
    };
    let out = drain(Box::new(child.stdout.take().unwrap()));
    let err = drain(Box::new(child.stderr.take().unwrap()));
    let status = loop {
        if let Some(status) = child.try_wait()? {
            break status;
        }
        if Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            bail!("Timed out waiting for the bar. The outcome is unknown.")
        }
        thread::sleep(Duration::from_millis(10));
    };
    let error = err.join().unwrap()?;
    ensure!(
        status.success(),
        "Could not contact the running bar. {}",
        error.trim()
    );
    Ok(out.join().unwrap()?.trim().to_owned())
}

#[derive(serde::Deserialize)]
pub(super) struct Instance {
    pub(super) config_path: PathBuf,
    pub(super) id: String,
}

pub(super) fn instances() -> Result<Vec<Instance>> {
    let mut cmd = Command::new("qs");
    cmd.args(["list", "--all", "--json"]);
    let data = reply(cmd, Instant::now() + LIMIT)?;
    // Quickshell 0.3.2 reports an empty list as plain text.
    if data == "No running instances." {
        return Ok(Vec::new());
    }
    serde_json::from_str(&data).context("Invalid Quickshell instance list")
}

impl Installation {
    fn rpc(&self, args: &[&str], deadline: Instant) -> Result<String> {
        let mut cmd = self.target("ipc");
        cmd.args(["call", "pleat"]).args(args);
        reply(cmd, deadline)
    }

    fn summary(&self, deadline: Instant) -> Result<Value> {
        let response = self.rpc(&["summary"], deadline)?;
        serde_json::from_str(&response).context("The bar did not provide a status summary")
    }

    pub(super) fn started(&self, launch: &str) -> Result<()> {
        let deadline = Instant::now() + LIMIT;
        loop {
            if let Ok(state) = self.summary(deadline)
                && state["launch"] == launch
            {
                println!(
                    "Started Pleat on {} with profile {}.",
                    value(&state["screen"]),
                    value(&state["profile"])
                );
                return Ok(());
            }
            ensure!(
                Instant::now() < deadline,
                "Could not confirm that the new bar started. Check `pleat status`."
            );
            thread::sleep(Duration::from_millis(60));
        }
    }

    pub fn stop(&self) -> Result<ExitCode> {
        let legacy = self.legacy_instance();
        let status = self.target_for("kill", legacy.as_deref()).status()?;
        if !status.success() {
            return Ok(ExitCode::from(status.code().unwrap_or(1) as u8));
        }
        // A failed IPC call alone cannot distinguish a stopped bar from a
        // running shell that does not implement the summary method.
        let deadline = Instant::now() + LIMIT;
        let current = self.shell.join("shell.qml");
        while instances()
            .context("Could not confirm shutdown")?
            .iter()
            .any(|instance| match &legacy {
                Some(id) => instance.id == *id,
                None => instance.config_path == current,
            })
        {
            ensure!(Instant::now() < deadline, "Timed out confirming shutdown");
            thread::sleep(Duration::from_millis(40));
        }
        println!("Stopped Pleat.");
        Ok(ExitCode::SUCCESS)
    }

    pub fn status(&self) -> Result<ExitCode> {
        let s = self.summary(Instant::now() + LIMIT)?;
        let file = s["path"].as_str().context("Missing active layout")?;
        println!("Config       {}", path(Path::new(file)));
        for (label, key) in [
            ("Profile", "profile"),
            ("Display", "screen"),
            ("Revision", "revision"),
            ("Widgets", "count"),
        ] {
            println!("{label:<13}{}", value(&s[key]));
        }
        if let Some(error) = s["error"].as_str().filter(|e| !e.is_empty()) {
            println!("Last error   {error}");
        }
        Ok(ExitCode::SUCCESS)
    }

    pub fn reload(&self) -> Result<ExitCode> {
        let deadline = Instant::now() + LIMIT;
        let id = self.rpc(&["requestReload"], deadline)?;
        ensure!(
            id.contains('/'),
            "Bar did not acknowledge the reload. Restart Pleat to enable confirmation."
        );
        loop {
            ensure!(
                Instant::now() < deadline,
                "Reload timed out. The outcome is unknown."
            );
            let result = self
                .rpc(&["reloadResult", &id], deadline)
                .context("Reload confirmation interrupted")?;
            let report: Value = serde_json::from_str(&result).context("Invalid reload response")?;
            if report["state"] != "pending" {
                return display(&report);
            }
            thread::sleep(Duration::from_millis(40));
        }
    }
}

fn display(report: &Value) -> Result<ExitCode> {
    let revision = &report["revision"];
    let details = &report["details"];
    match report["state"].as_str() {
        Some("unchanged") => println!("Already up to date. Running revision {revision}."),
        Some("applied") => {
            println!("Reloaded revision {revision}");
            for change in details.as_array().into_iter().flatten() {
                let id = value(&change["id"]);
                println!("  {} {id}", value(&change["action"]));
                let setting = |v: &Value| {
                    if v.is_null() {
                        "unset".to_owned()
                    } else {
                        value(v)
                    }
                };
                for field in change["settings"].as_array().into_iter().flatten() {
                    println!(
                        "    {id}.{}    {} → {}",
                        value(&field["key"]),
                        setting(&field["before"]),
                        setting(&field["after"])
                    );
                }
            }
        }
        Some("rejected") => {
            let mut reason = value(&report["error"]);
            let mut kept = format!("profile {}", value(&report["profile"]));
            if !details.is_null() {
                let name = format!("{}.{}", value(&details["instance"]), value(&details["key"]));
                let site = &details["site"];
                reason = format!(
                    "{}:{}  {name} received {}. Expected {}.",
                    value(&site["file"]),
                    site["line"],
                    details["received"],
                    constraints(&details["spec"])
                );
                if let Some(previous) = details.get("accepted") {
                    kept = format!("{name} set to {previous}")
                }
            }
            crate::terminal::print_error(&format!(
                "Could not reload {}\n{reason}\n\nStill running revision {revision} with {kept}.",
                value(&report["path"])
            ));
            // Historically reload returned the IPC delivery status.
        }
        Some("superseded") => bail!("A newer request superseded this reload."),
        Some("expired") => bail!("The bar no longer has this reload result."),
        Some("restarted") => bail!("The bar restarted before reload confirmation."),
        _ => bail!("Unknown reload outcome"),
    }
    Ok(ExitCode::SUCCESS)
}

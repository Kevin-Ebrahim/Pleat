use super::Installation;
use anyhow::{Context, Result, bail, ensure};
use serde::Deserialize;
use serde_json::Value;
use std::{
    fs::{File, TryLockError},
    io::Read,
    num::NonZeroU64,
    path::{Path, PathBuf},
    process::{Command, ExitCode, Output, Stdio},
    sync::mpsc,
    thread,
    time::{Duration, Instant},
};

const LIMIT: Duration = Duration::from_secs(4);

fn remaining(deadline: Instant) -> Result<Duration> {
    deadline
        .checked_duration_since(Instant::now())
        .context("Timed out waiting for the bar. The outcome is unknown.")
}

fn retry(deadline: Instant) -> Result<()> {
    thread::sleep(remaining(deadline)?.min(Duration::from_millis(40)));
    Ok(())
}

// Replies can exceed a pipe buffer. A descendant holding a pipe open must
// not extend the operation's deadline after the command itself exits.
fn output(mut cmd: Command, deadline: Instant) -> Result<Output> {
    remaining(deadline)?;
    let mut child = cmd.stdout(Stdio::piped()).stderr(Stdio::piped()).spawn()?;
    let drain = |mut pipe: Box<dyn Read + Send>| {
        let (tx, rx) = mpsc::channel();
        thread::spawn(move || {
            let mut bytes = Vec::new();
            let _ = tx.send(pipe.read_to_end(&mut bytes).map(|_| bytes));
        });
        rx
    };
    let out = drain(Box::new(child.stdout.take().unwrap()));
    let err = drain(Box::new(child.stderr.take().unwrap()));
    let status = loop {
        if let Some(status) = child.try_wait()? {
            break status;
        }
        if let Err(error) = remaining(deadline) {
            let _ = child.kill();
            let _ = child.wait();
            return Err(error);
        }
        thread::sleep(Duration::from_millis(10));
    };
    let read = |rx: mpsc::Receiver<std::io::Result<Vec<u8>>>| -> Result<Vec<u8>> {
        Ok(rx
            .recv_timeout(remaining(deadline)?)
            .context("Timed out reading the bar's reply")??)
    };
    Ok(Output {
        status,
        stdout: read(out)?,
        stderr: read(err)?,
    })
}

fn reply(cmd: Command, deadline: Instant) -> Result<String> {
    let result = output(cmd, deadline)?;
    ensure!(
        result.status.success(),
        "Could not contact the running bar. {}",
        String::from_utf8_lossy(&result.stderr).trim()
    );
    Ok(String::from_utf8(result.stdout)?.trim().to_owned())
}

#[derive(Deserialize)]
struct Instance {
    config_path: PathBuf,
    id: String,
}

fn instances(deadline: Instant) -> Result<Vec<Instance>> {
    let mut cmd = Command::new("qs");
    cmd.args(["list", "--all", "--json"]);
    let data = reply(cmd, deadline)?;
    // Quickshell 0.3.2 reports an empty list as plain text.
    if data == "No running instances." {
        return Ok(Vec::new());
    }
    serde_json::from_str(&data).context("Invalid Quickshell instance list")
}

#[derive(Deserialize)]
pub struct Summary {
    pub path: PathBuf,
    pub profile: String,
    pub screen: String,
    pub revision: NonZeroU64,
    pub count: usize,
    pub error: String,
    launch: Option<String>,
}

impl Summary {
    fn parse(text: &str) -> Result<Self> {
        let summary: Self = serde_json::from_str(text).context("Invalid bar summary")?;
        ensure!(
            summary.path.is_absolute() && !summary.profile.is_empty() && !summary.screen.is_empty(),
            "Incomplete bar summary"
        );
        Ok(summary)
    }
}

pub enum StartOutcome {
    Started(Summary),
    AlreadyRunning(Summary),
}

#[derive(Deserialize)]
pub struct SettingChange {
    pub key: String,
    pub before: Option<Value>,
    pub after: Option<Value>,
}

#[derive(Deserialize)]
#[serde(tag = "action")]
pub enum Change {
    Added {
        id: String,
    },
    Removed {
        id: String,
    },
    Updated {
        id: String,
        settings: Vec<SettingChange>,
    },
}

#[derive(Deserialize)]
pub struct Rejection {
    #[serde(flatten)]
    pub setting: pleat::RejectedSetting,
    pub accepted: Option<Value>,
}

#[derive(Deserialize)]
#[serde(tag = "state", rename_all = "lowercase")]
pub enum ReloadOutcome {
    Applied {
        revision: NonZeroU64,
        details: Vec<Change>,
    },
    Unchanged {
        revision: NonZeroU64,
    },
    Rejected {
        revision: NonZeroU64,
        path: PathBuf,
        profile: String,
        error: String,
        details: Option<Box<Rejection>>,
    },
}

#[derive(Deserialize)]
#[serde(tag = "state", rename_all = "lowercase")]
enum ReloadReply {
    Pending,
    Superseded,
    Expired,
    Restarted,
    Failed {
        error: String,
    },
    #[serde(untagged)]
    Complete(ReloadOutcome),
}

// Pin a single operation to one instance, including all confirmation polls.
pub struct Bar {
    id: String,
    pub(super) legacy: bool,
    deadline: Instant,
}

impl Installation {
    pub fn running(&self) -> Result<Option<Bar>> {
        self.find(Instant::now() + LIMIT)
    }

    fn find(&self, deadline: Instant) -> Result<Option<Bar>> {
        let current = self.shell.join("shell.qml");
        let legacy = self.shell.with_file_name("native").join("shell.qml");
        let found = instances(deadline)?
            .into_iter()
            .filter(|i| i.config_path == current || i.config_path == legacy)
            .min_by_key(|i| i.config_path != current);
        let Some(instance) = found else {
            return Ok(None);
        };
        ensure!(!instance.id.is_empty(), "Missing Quickshell instance ID");
        Ok(Some(Bar {
            id: instance.id,
            legacy: instance.config_path == legacy,
            deadline,
        }))
    }

    pub fn start(
        &self,
        path: &Path,
        fallback: bool,
        profile: Option<&str>,
    ) -> Result<StartOutcome> {
        let deadline = Instant::now() + LIMIT;
        // Serialize the check and launch for this installation. Keep -n as
        // protection against another caller starting Quickshell directly.
        let lock = File::open(&self.shell)?;
        loop {
            match lock.try_lock() {
                Ok(()) => break,
                Err(TryLockError::WouldBlock) => retry(deadline)?,
                Err(TryLockError::Error(error)) => return Err(error.into()),
            }
        }
        if let Some(bar) = self.find(deadline)? {
            Self::check_legacy(bar.legacy)?;
            return Ok(StartOutcome::AlreadyRunning(bar.ready()?));
        }
        let snapshot = pleat::snapshot(path, &self.defaults, profile);
        if let pleat::Outcome::Error(error) = &snapshot.outcome {
            bail!("{error}");
        }
        let launch = format!("{}-{:?}", std::process::id(), std::time::SystemTime::now());
        let mut qs = self.bar_command(fallback, profile)?;
        qs.arg("-d").env("PLEAT_LAUNCH", &launch);
        let bytes = self.prepare(&mut qs, &snapshot, &self.shell)?;
        let result = output(qs, deadline).map_err(|error| super::launch_error(error, bytes))?;
        ensure!(
            result.status.success(),
            "Could not start Pleat. {}",
            String::from_utf8_lossy(&result.stderr).trim()
        );
        let bar = loop {
            if let Some(bar) = self.find(deadline)? {
                break bar;
            }
            retry(deadline)?;
        };
        let summary = bar.ready()?;
        ensure!(
            summary.launch.as_deref() == Some(&launch),
            "A different bar started. Check `pleat status`."
        );
        Ok(StartOutcome::Started(summary))
    }
}

impl Bar {
    pub(super) fn target(&self, action: &str) -> Command {
        let mut qs = Command::new("qs");
        qs.args([action, "--id", &self.id]);
        qs
    }

    fn rpc(&self, args: &[&str]) -> Result<String> {
        let mut cmd = self.target("ipc");
        cmd.args(["call", "pleat"]).args(args);
        reply(cmd, self.deadline)
    }

    pub fn summary(&self) -> Result<Summary> {
        Summary::parse(&self.rpc(&["summary"])?)
    }

    fn ready(&self) -> Result<Summary> {
        // An instance can appear in qs list before its IPC handler is ready.
        loop {
            match self.rpc(&["summary"]) {
                Ok(response) => return Summary::parse(&response),
                Err(error) => retry(self.deadline).context(error)?,
            }
        }
    }

    pub fn stop(self) -> Result<ExitCode> {
        let result = output(self.target("kill"), self.deadline)?;
        if !result.status.success() {
            eprint!("{}", String::from_utf8_lossy(&result.stderr));
            return Ok(ExitCode::from(result.status.code().unwrap_or(1) as u8));
        }
        while instances(self.deadline)
            .context("Could not confirm shutdown")?
            .iter()
            .any(|instance| instance.id == self.id)
        {
            retry(self.deadline)?;
        }
        Ok(ExitCode::SUCCESS)
    }

    pub fn reload(self) -> Result<ReloadOutcome> {
        let id = self.rpc(&["requestReload"])?;
        ensure!(
            id.split_once('/').is_some_and(
                |(session, seq)| !session.is_empty() && seq.parse::<NonZeroU64>().is_ok()
            ),
            "Bar did not acknowledge the reload. Restart Pleat to enable confirmation."
        );
        loop {
            let result = self
                .rpc(&["reloadResult", &id])
                .context("Reload confirmation interrupted")?;
            match serde_json::from_str(&result).context("Invalid reload response")? {
                ReloadReply::Pending => retry(self.deadline)?,
                ReloadReply::Failed { error } => bail!("Could not validate the reload. {error}"),
                ReloadReply::Superseded => bail!("A newer request superseded this reload."),
                ReloadReply::Expired => bail!("The bar no longer has this reload result."),
                ReloadReply::Restarted => bail!("The bar restarted before reload confirmation."),
                ReloadReply::Complete(outcome) => return Ok(outcome),
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_operation_deadline_also_bounds_subprocesses() {
        let mut command = Command::new("sleep");
        command.arg("10");
        let deadline = Instant::now() + Duration::from_millis(50);
        let error = output(command, deadline).unwrap_err();
        assert!(error.to_string().contains("Timed out"));
        assert!(output(Command::new("true"), deadline).is_err());
    }
}

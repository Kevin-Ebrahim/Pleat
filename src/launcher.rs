pub mod runtime;
use anyhow::{Context, Result, ensure};
use pleat::Snapshot;
use std::{
    env,
    io::{self, BufRead, BufReader},
    os::{
        fd::{AsFd, OwnedFd},
        unix::{net::UnixStream, process::CommandExt},
    },
    path::{Path, PathBuf},
    process::Command,
};

pub struct Installation {
    pub executable: PathBuf,
    pub shell: PathBuf,
    pub defaults: PathBuf,
}

impl Installation {
    pub fn locate() -> Result<Self> {
        let executable = env::current_exe()?;
        let parent = executable
            .parent()
            .context("missing executable directory")?;
        // A checkout can move after compilation. Only recognise Cargo's
        // target/<profile> layout when the manifest travelled with it.
        let root = parent
            .parent()
            .filter(|target| target.ends_with("target") && !parent.join("ui").exists())
            .and_then(|target| target.parent())
            .filter(|root| root.join("Cargo.toml").is_file())
            .unwrap_or(parent);
        for name in ["ui/shell.qml", "ui/qmldir"] {
            let file = root.join(name);
            ensure!(
                file.is_file(),
                "missing {}. Keep ui/ and config/ beside the Pleat executable",
                file.display()
            );
        }
        // The validator must report missing layouts and definitions in
        // the snapshot so the running shell can watch for their return.
        Ok(Self {
            shell: root.join("ui"),
            defaults: root.join("config"),
            executable,
        })
    }

    // Single IPC calls can fall back to Quickshell's path lookup on older hosts.
    fn target(&self, action: &str) -> Command {
        match self.running() {
            Ok(Some(bar)) => bar.target(action),
            _ => self.current_target(action),
        }
    }

    fn current_target(&self, action: &str) -> Command {
        let mut qs = Command::new("qs");
        qs.args([action, "-p"]).arg(&self.shell);
        qs
    }

    // These methods were added after the native/ migration. A repeated key
    // should dispatch once, without listing instances or retrying a toggle.
    pub fn adjust(&self, method: &str) -> io::Error {
        self.current_target("ipc")
            .args(["call", "pleat", method])
            .exec()
    }

    pub fn call(&self, method: &str) -> io::Error {
        self.target("ipc").args(["call", "pleat", method]).exec()
    }

    pub fn refresh_layout(&self) {
        // A portable bar may still be watching the bundled layout.
        let _ = self
            .target("ipc")
            .args(["call", "pleat", "reload"])
            .output();
    }

    fn check_legacy(legacy: bool) -> Result<()> {
        ensure!(
            !legacy,
            "Pleat is still running from native/. Run `pleat stop` before starting the updated bar"
        );
        Ok(())
    }

    fn bar_command(&self, fallback: bool, profile: Option<&str>) -> Result<Command> {
        let mut qs = Command::new("qs");
        if let Some(name) = profile {
            qs.env("PLEAT_PROFILE", name);
        }
        crate::state::migrate()?;
        qs.env("PLEAT_BUNDLED_LAYOUT", if fallback { "1" } else { "0" })
            .env_remove("PLEAT_WIDGET_PREVIEW")
            .env_remove("PLEAT_PREVIEW_ARGS")
            .env_remove("PLEAT_PREVIEW_SOCKET");
        Ok(qs)
    }

    pub fn launch(
        &self,
        snapshot: &Snapshot<'_>,
        fallback: bool,
        profile: Option<&str>,
    ) -> Result<()> {
        if let Ok(Some(bar)) = self.running() {
            Self::check_legacy(bar.legacy)?;
        }
        self.exec(self.bar_command(fallback, profile)?, snapshot, &self.shell)
    }

    pub fn preview(
        &self,
        snapshot: &Snapshot<'_>,
        manifest: &Path,
        verbose: bool,
        overrides: &[String],
    ) -> Result<()> {
        // Keep the foreground PID as the IPC target. The reader owns the
        // event socket until Quickshell closes the log stream.
        let (input, output) = UnixStream::pair()?;
        let stdout = io::stdout().as_fd().try_clone_to_owned()?;
        let stderr = io::stderr().as_fd().try_clone_to_owned()?;
        let mut reader = Command::new(&self.executable);
        reader
            .arg("preview-log")
            .arg(manifest)
            .stdin(OwnedFd::from(input))
            .process_group(0);
        if verbose {
            reader.arg("--verbose");
        }
        let mut child = reader.spawn()?;
        drop(reader);
        let mut address = String::new();
        output.set_read_timeout(Some(std::time::Duration::from_secs(5)))?;
        BufReader::new(&output).read_line(&mut address)?;
        ensure!(address.ends_with('\n'), "preview reader did not start");
        // Replay the original arguments, including duplicates. A new declaration
        // can change how a literal should be parsed on the next save.
        let args: Vec<_> = overrides.iter().map(|arg| format!("--set={arg}")).collect();
        let mut qs = Command::new("qs");
        qs.arg("--no-color")
            .stdout(OwnedFd::from(output.try_clone()?))
            .stderr(OwnedFd::from(output))
            .env("PLEAT_PREVIEW_SOCKET", address.trim_end())
            .env("PLEAT_PREVIEW_ARGS", serde_json::to_string(&args)?)
            .env("PLEAT_WIDGET_PREVIEW", "1")
            .env_remove("PLEAT_PROFILE")
            .env_remove("PLEAT_BUNDLED_LAYOUT");
        let result = self.exec(qs, snapshot, &self.shell.join("preview.qml"));
        // exec can redirect both descriptors before failing. Restore them
        // before waiting, so the reader sees EOF and the caller sees the error.
        rustix::stdio::dup2_stdout(stdout)?;
        rustix::stdio::dup2_stderr(stderr)?;
        child.wait()?;
        result
    }

    fn prepare(&self, qs: &mut Command, snapshot: &Snapshot<'_>, shell: &Path) -> Result<usize> {
        let data = if shell == self.shell {
            serde_json::to_string(&snapshot.runtime_report(crate::terminal::diagnostic))?
        } else {
            crate::widget::preview::report(snapshot)?
        };
        qs.env("PLEAT_SNAPSHOT", &data)
            .env("PLEAT_EXECUTABLE", &self.executable)
            .args(["-n", "-p"])
            .arg(shell);
        Ok(data.len())
    }

    fn exec(&self, mut qs: Command, snapshot: &Snapshot<'_>, shell: &Path) -> Result<()> {
        let bytes = self.prepare(&mut qs, snapshot, shell)?;
        Err(launch_error(qs.exec().into(), bytes))
    }
}

const QS_HELP: &str =
    "could not launch Quickshell (qs). Install Quickshell 0.3.2 and put qs on PATH";

fn launch_error(error: anyhow::Error, bytes: usize) -> anyhow::Error {
    match error.downcast_ref::<io::Error>().map(io::Error::kind) {
        Some(io::ErrorKind::ArgumentListTooLong) => anyhow::anyhow!(
            "Quickshell launch exceeded the system argument or environment limit (PLEAT_SNAPSHOT is {bytes} bytes). Reduce the layout or the environment size"
        ),
        Some(_) => error.context(QS_HELP),
        None => error,
    }
}

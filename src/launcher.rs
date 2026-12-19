mod runtime;
use anyhow::{Context, Result, ensure};
use pleat::Snapshot;
use std::{env, io, os::unix::process::CommandExt, path::PathBuf, process::Command};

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

    // Path-based selection stops working as soon as the old files disappear.
    // Match only this installation and prefer its current shell if both exist.
    fn legacy_instance(&self) -> Option<String> {
        #[derive(serde::Deserialize)]
        struct Instance {
            config_path: PathBuf,
            id: String,
        }

        let output = Command::new("qs")
            .args(["list", "--all", "--json"])
            .output()
            .ok()?;
        // Quickshell prints plain text instead of JSON when the list is empty.
        let instances: Vec<Instance> = serde_json::from_slice(&output.stdout).ok()?;
        let current = self.shell.join("shell.qml");
        if instances
            .iter()
            .any(|instance| instance.config_path == current)
        {
            return None;
        }
        let legacy = self.shell.with_file_name("native").join("shell.qml");
        instances
            .into_iter()
            .find(|instance| instance.config_path == legacy)
            .map(|instance| instance.id)
    }

    fn target(&self, action: &str) -> Command {
        let Some(id) = self.legacy_instance() else {
            return self.current_target(action);
        };
        let mut qs = Command::new("qs");
        qs.args([action, "--id", &id]);
        qs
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

    pub fn launch(
        &self,
        snapshot: &Snapshot<'_>,
        detached: bool,
        fallback: bool,
        profile: Option<&str>,
    ) -> Result<()> {
        let mut qs = Command::new("qs");
        ensure!(
            self.legacy_instance().is_none(),
            "Pleat is still running from native/. Run `pleat stop` before starting the updated bar"
        );
        if detached {
            qs.arg("-d");
        }
        // LiveConfig runs check again on each save. Keep explicit overrides
        // but let automatic hostname selection follow edits to the layout.
        if let Some(name) = profile {
            qs.env("PLEAT_PROFILE", name);
        }
        crate::state::migrate()?;
        qs.env("PLEAT_BUNDLED_LAYOUT", if fallback { "1" } else { "0" })
            .env_remove("PLEAT_WIDGET_PREVIEW");
        self.exec(qs, snapshot, &self.shell, detached)
    }

    pub fn preview(
        &self,
        snapshot: &Snapshot<'_>,
        manifest: &std::path::Path,
        verbose: bool,
        overrides: &[String],
    ) -> Result<()> {
        let mut qs = Command::new("qs");
        // Keep the terminal process as the Quickshell IPC target. Its log
        // reader exits at EOF when the preview stops, including on Ctrl+C.
        let (input, output) = io::pipe()?;
        let mut reader = Command::new(&self.executable);
        reader.arg("preview-log").arg(manifest).stdin(input);
        if verbose {
            reader.arg("--verbose");
        }
        let mut child = reader.spawn()?;
        drop(reader);
        qs.arg("--no-color")
            .stdout(output.try_clone()?)
            .stderr(output);
        qs.env("PLEAT_PREVIEW_OVERRIDES", serde_json::to_string(overrides)?)
            .env("PLEAT_WIDGET_PREVIEW", "1")
            .env_remove("PLEAT_PROFILE")
            .env_remove("PLEAT_BUNDLED_LAYOUT");
        let result = self.exec(qs, snapshot, &self.shell.join("preview.qml"), false);
        let _ = child.wait();
        result
    }

    fn exec(
        &self,
        mut qs: Command,
        snapshot: &Snapshot<'_>,
        shell: &std::path::Path,
        detached: bool,
    ) -> Result<()> {
        let data = serde_json::to_string(snapshot)?;
        qs.env("PLEAT_SNAPSHOT", &data)
            .env("PLEAT_EXECUTABLE", &self.executable)
            .args(["-n", "-p"])
            .arg(shell);
        if detached {
            let launch = format!("{}-{:?}", std::process::id(), std::time::SystemTime::now());
            let output = qs.env("PLEAT_LAUNCH", &launch).output()?;
            ensure!(
                output.status.success(),
                "Could not start Pleat. {}",
                String::from_utf8_lossy(&output.stderr).trim()
            );
            return self.started(&launch);
        }
        let error = qs.exec();
        if error.kind() == io::ErrorKind::ArgumentListTooLong {
            anyhow::bail!(
                "Quickshell launch exceeded the system argument or environment limit (PLEAT_SNAPSHOT is {} bytes). Reduce the layout or the environment size",
                data.len()
            );
        }
        Err(error).context(
            "could not launch Quickshell (qs). Install Quickshell 0.3.2 and put qs on PATH",
        )
    }
}

use anyhow::{Context, Result, ensure};
use pleat::Snapshot;
use std::{env, io, os::unix::process::CommandExt, path::PathBuf, process::Command};

pub struct Installation {
    executable: PathBuf,
    shell: PathBuf,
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
            .filter(|target| target.ends_with("target") && !parent.join("native").exists())
            .and_then(|target| target.parent())
            .filter(|root| root.join("Cargo.toml").is_file())
            .unwrap_or(parent);
        for name in ["native/shell.qml", "native/qmldir"] {
            let file = root.join(name);
            ensure!(
                file.is_file(),
                "missing {}. Keep native/ and config/ beside the Pleat executable",
                file.display()
            );
        }
        // The validator must report missing layouts and definitions in
        // the snapshot so the running shell can watch for their return.
        Ok(Self {
            shell: root.join("native"),
            defaults: root.join("config"),
            executable,
        })
    }

    pub fn stop(&self) -> io::Error {
        Command::new("qs")
            .args(["kill", "-p"])
            .arg(&self.shell)
            .exec()
    }

    pub fn call(&self, method: &str) -> io::Error {
        Command::new("qs")
            .args(["ipc", "-p"])
            .arg(&self.shell)
            .args(["call", "pleat", method])
            .exec()
    }

    pub fn launch(&self, snapshot: &Snapshot<'_>, detached: bool) -> Result<()> {
        let mut qs = Command::new("qs");
        if detached {
            qs.arg("-d");
        }
        let data = serde_json::to_string(snapshot)?;
        let error = qs
            .env("PLEAT_SNAPSHOT", &data)
            .env("PLEAT_EXECUTABLE", &self.executable)
            .args(["-n", "-p"])
            .arg(&self.shell)
            .exec();
        if error.kind() == io::ErrorKind::ArgumentListTooLong {
            anyhow::bail!(
                "Quickshell launch exceeded the system argument or environment limit (PLEAT_SNAPSHOT is {} bytes). Reduce the layout or the environment size",
                data.len()
            );
        }
        Err(error).context("could not launch Quickshell (qs)")
    }
}

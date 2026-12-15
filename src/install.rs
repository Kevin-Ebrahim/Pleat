use crate::{launcher::Installation, layout, release};
use anyhow::{Context, Result, ensure};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use std::{
    env, fs,
    os::unix::fs::symlink,
    path::{Path, PathBuf},
    process::Command,
};

const MARKER: &str = ".pleat-install";

pub struct Local {
    base: PathBuf,
    app: PathBuf,
    link: PathBuf,
}

impl Local {
    pub fn locate() -> Result<Self> {
        let home = env::home_dir().context("could not locate your home directory")?;
        let base = pleat::xdg("XDG_DATA_HOME", ".local/share").join("pleat");
        ensure!(
            home.is_absolute() && base.is_absolute(),
            "HOME and XDG_DATA_HOME must be absolute"
        );
        Ok(Self {
            app: base.join("app"),
            base,
            link: home.join(".local/bin/pleat"),
        })
    }

    fn check_owner(&self) -> Result<()> {
        ensure!(
            !self.app.is_symlink()
                && fs::read_to_string(self.app.join(MARKER)).as_deref().ok() == Some("pleat\n"),
            "no managed Pleat installation at {}. Run ./pleat install from an extracted release",
            self.app.display()
        );
        ensure!(
            fs::read_link(&self.link).ok() == Some(self.app.join("pleat")),
            "{} is not the installed Pleat link",
            self.link.display()
        );
        Ok(())
    }

    fn lock(&self) -> Result<fs::File> {
        let lock = fs::File::open(&self.base)?;
        lock.try_lock()
            .context("another Pleat installation change is in progress")?;
        Ok(lock)
    }

    pub fn install(&self, source: &Installation) -> Result<()> {
        fs::create_dir_all(&self.base)?;
        let _lock = self.lock()?;
        let replace = self.app.try_exists()?;
        if replace {
            self.check_owner()?;
            ensure!(
                self.app.join("pleat").canonicalize()? != env::current_exe()?,
                "Pleat is already installed"
            );
        } else {
            ensure!(
                !self.link.try_exists()? && !self.link.is_symlink(),
                "refusing to overwrite {}",
                self.link.display()
            );
        }

        let stage = tempfile::tempdir_in(&self.base)?;
        let destination = stage.path().canonicalize()?;
        ensure!(
            !destination.starts_with(&source.shell) && !destination.starts_with(&source.defaults),
            "cannot install inside the source ui/ or config/ directory"
        );
        let candidate = stage.path().join("app");
        fs::create_dir(&candidate)?;
        fs::copy(&source.executable, candidate.join("pleat"))?;
        copy_tree(&source.shell, &candidate.join("ui"))?;
        copy_tree(&source.defaults, &candidate.join("config"))?;
        self.activate(&candidate, replace)?;
        println!("Installed {}", self.link.display());
        let bin = self.link.parent().unwrap();
        if !env::split_paths(&env::var_os("PATH").unwrap_or_default()).any(|dir| dir == bin) {
            println!(
                "Add {} to PATH to run pleat from any directory.",
                bin.display()
            );
        }
        Ok(())
    }

    pub fn update(&self) -> Result<()> {
        self.check_owner()?;
        let _lock = self.lock()?;
        ensure!(
            self.app.join("pleat").canonicalize()? == env::current_exe()?,
            "run {} update to update your installed copy",
            self.link.display()
        );
        self.require_stopped()?;
        let stage = tempfile::tempdir_in(&self.base)?;
        if let Some(version) = release::download(stage.path())? {
            self.activate(&stage.path().join("pleat"), true)?;
            println!("Updated Pleat to {version}.");
        } else {
            println!("Pleat is up to date.");
        }
        Ok(())
    }

    fn activate(&self, candidate: &Path, replace: bool) -> Result<()> {
        let binary = candidate.join("pleat");
        let check = |layout: &Path| -> Result<()> {
            let result = Command::new(&binary)
                .args(["check", "--config"])
                .arg(layout)
                .output()?;
            ensure!(
                result.status.success(),
                "{}",
                String::from_utf8_lossy(&result.stderr).trim()
            );
            Ok(())
        };
        check(&candidate.join("config/pleat.yaml")).context("invalid release layout")?;
        let user = layout::personal();
        if replace && user.is_file() {
            check(&user).context("update cancelled. Your personal layout failed validation")?;
        }
        fs::write(candidate.join(MARKER), "pleat\n")?;
        if replace {
            self.check_owner()?;
            self.require_stopped()?;
            // The old copy moves into the temporary directory in the same operation.
            renameat_with(CWD, candidate, CWD, &self.app, RenameFlags::EXCHANGE)?;
        } else {
            fs::create_dir_all(self.link.parent().unwrap())?;
            renameat_with(CWD, candidate, CWD, &self.app, RenameFlags::NOREPLACE)?;
            if let Err(error) = symlink(self.app.join("pleat"), &self.link) {
                fs::rename(&self.app, candidate)?;
                return Err(error.into());
            }
        }
        Ok(())
    }

    fn require_stopped(&self) -> Result<()> {
        let shell = self.app.canonicalize()?.join("ui");
        let running = Command::new("qs")
            .args(["ipc", "-p"])
            .arg(shell)
            .args(["call", "pleat", "status"])
            .output()
            .is_ok_and(|out| out.status.success());
        ensure!(!running, "Pleat is running. Run pleat stop and try again");
        Ok(())
    }

    pub fn uninstall(&self) -> Result<()> {
        self.check_owner()?;
        let _lock = self.lock()?;
        self.require_stopped()?;
        fs::remove_file(&self.link)?;
        fs::remove_dir_all(&self.app)?;
        println!("Removed Pleat. Kept your personal configuration.");
        Ok(())
    }
}

fn copy_tree(source: &Path, target: &Path) -> Result<()> {
    ensure!(
        !source.is_symlink(),
        "cannot install a symlink at {}",
        source.display()
    );
    fs::create_dir(target)?;
    for entry in fs::read_dir(source)? {
        let entry = entry?;
        let dest = target.join(entry.file_name());
        let kind = entry.file_type()?;
        if kind.is_dir() {
            copy_tree(&entry.path(), &dest)?;
        } else {
            ensure!(kind.is_file(), "cannot install {}", entry.path().display());
            fs::copy(entry.path(), dest)?;
        }
    }
    Ok(())
}

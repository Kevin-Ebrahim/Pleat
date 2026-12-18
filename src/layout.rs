use anyhow::{Context, Result, ensure};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use std::{
    env, fs, io,
    os::unix::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
};

pub fn personal() -> PathBuf {
    pleat::xdg("XDG_CONFIG_HOME", ".config").join("pleat/pleat.yaml")
}

pub fn create(path: &Path, defaults: &Path, modular: bool) -> Result<bool> {
    if path.is_file() {
        return Ok(false);
    }
    let absolute = std::path::absolute(path)?;
    let dir = absolute.parent().context("invalid layout path")?;
    fs::create_dir_all(dir)?;
    let mut file = tempfile::NamedTempFile::new_in(dir)?;
    if modular {
        ensure!(
            !path.is_symlink()
                && !path.try_exists()?
                && absolute.file_name().is_some_and(|n| n != "parts"),
            "cannot create modular layout at {}",
            path.display()
        );
        let examples = defaults.join("examples");
        io::copy(
            &mut fs::File::open(examples.join("modular.yaml"))?,
            &mut file,
        )?;
        // Publish the complete set of imports before the bar sees the entry file.
        let stage = tempfile::tempdir_in(dir)?;
        let source = stage.path().join("parts");
        fs::create_dir(&source)?;
        for name in ["bar.yaml", "appearance.yaml"] {
            fs::copy(examples.join("parts").join(name), source.join(name))?;
        }
        let target = dir.join("parts");
        renameat_with(CWD, source, CWD, &target, RenameFlags::NOREPLACE).with_context(|| {
            format!(
                "could not create {} without overwriting existing files",
                target.display()
            )
        })?;
    } else {
        io::copy(&mut fs::File::open(defaults.join("pleat.yaml"))?, &mut file)?;
    }
    file.persist_noclobber(path)
        .with_context(|| format!("could not create {}", path.display()))?;
    Ok(true)
}

pub fn edit(path: &Path) -> Result<ExitCode> {
    let editor = ["VISUAL", "EDITOR"]
        .into_iter()
        .filter_map(|key| env::var(key).ok())
        .find(|value| !value.trim().is_empty())
        .unwrap_or_else(|| "vi".into());
    let args = shlex::split(&editor).context("unmatched quote in editor command")?;
    ensure!(!args.is_empty(), "empty editor command");
    let error = Command::new(&args[0])
        .args(&args[1..])
        .arg(std::path::absolute(path)?)
        .exec();
    Err(error).with_context(|| format!("could not open {editor}. Set VISUAL or EDITOR"))
}

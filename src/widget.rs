use crate::launcher::Installation;
use anyhow::{Context, Result, ensure};
use clap::{Subcommand, ValueEnum};
use pleat::{Outcome, valid_widget_id, widget_snapshot};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use std::{
    fs,
    path::{Path, PathBuf},
    process::ExitCode,
};

#[derive(Subcommand)]
pub enum Operation {
    /// Create a shareable package in a new directory
    New {
        directory: PathBuf,
        #[arg(long, value_enum, default_value = "command")]
        template: Template,
    },
    /// Validate a package or YAML file without running commands or QML
    Check { path: PathBuf },
    /// Run a trusted widget in a separate bar until Ctrl+C
    Preview { path: PathBuf },
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Template {
    /// Send a configurable reminder on click
    Command,
    /// Show a note with a copy button in a QML panel
    Popup,
    /// Count from the dynamic island with Tally
    Activity,
}

impl Operation {
    pub fn run(self, json: bool) -> Result<ExitCode> {
        ensure!(
            !json || matches!(self, Self::Check { .. }),
            "--json requires widget check"
        );
        let path = match &self {
            Self::New {
                directory,
                template,
            } => {
                create(&std::path::absolute(directory)?, *template)?;
                return Ok(ExitCode::SUCCESS);
            }
            Self::Check { path } | Self::Preview { path } => std::path::absolute(path)?,
        };
        let result = widget_snapshot(&path);
        if json {
            println!("{}", serde_json::to_string(&result)?);
            return Ok(ExitCode::from(
                matches!(result.outcome, Outcome::Error(_)) as u8
            ));
        }
        if let Outcome::Error(message) = &result.outcome {
            anyhow::bail!("{message}");
        }
        if matches!(self, Self::Preview { .. }) {
            Installation::locate()?.preview(&result)?;
        } else {
            println!("{}: widget valid", path.display());
        }
        Ok(ExitCode::SUCCESS)
    }
}

fn create(directory: &Path, template: Template) -> Result<()> {
    let id = directory
        .file_name()
        .and_then(|s| s.to_str())
        .filter(|s| valid_widget_id(s))
        .context(
            "use a lowercase directory name such as reading-list, with letters, digits and hyphens",
        )?;
    let parent = directory.parent().context("missing widget directory")?;
    let flat = directory.with_extension("yaml");
    ensure!(
        !flat.is_symlink() && !flat.try_exists()?,
        "{} already defines '{id}'",
        flat.display()
    );
    fs::create_dir_all(parent)?;
    // Publish all files together. A running layout can be watching for this ID.
    let staging = tempfile::tempdir_in(parent)?;
    let package = staging.path().join(id);
    fs::create_dir(&package)?;
    let label = id
        .split('-')
        .filter(|word| !word.is_empty())
        .map(|word| word[..1].to_ascii_uppercase() + &word[1..])
        .collect::<Vec<_>>()
        .join(" ");
    let body = match template {
        Template::Command => include_str!("../config/templates/command.yaml"),
        Template::Popup => {
            fs::write(
                package.join("Panel.qml"),
                include_str!("../config/templates/Panel.qml"),
            )?;
            include_str!("../config/templates/popup.yaml")
        }
        Template::Activity => {
            fs::write(
                package.join("Tally.qml"),
                include_str!("../config/examples/widgets/tally/Tally.qml"),
            )?;
            include_str!("../config/templates/activity.yaml")
        }
    };
    let manifest = format!("metadata:\n  name: \"{label}\"\nlabel: \"{label}\"\n{body}");
    fs::write(package.join("widget.yaml"), manifest)?;
    if let Outcome::Error(message) = widget_snapshot(&package).outcome {
        anyhow::bail!("{message}");
    }
    renameat_with(CWD, &package, CWD, directory, RenameFlags::NOREPLACE).with_context(|| {
        format!(
            "could not create {} without overwriting existing files",
            directory.display()
        )
    })?;
    println!("{}", directory.join("widget.yaml").display());
    Ok(())
}

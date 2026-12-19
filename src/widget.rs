mod distribution;
pub(crate) mod lookup;
pub(crate) mod preview;
mod source;
mod tree;

use crate::{launcher::Installation, layout};
use anyhow::{Context, Result, ensure};
use clap::{Subcommand, ValueEnum};
use pleat::{Outcome, valid_widget_id, widget_snapshot_with};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use std::{
    fs,
    path::{Path, PathBuf},
    process::ExitCode,
};

#[derive(Subcommand)]
pub enum Operation {
    /// Inspect a definition or instance in the selected layout
    Show { id: String },
    /// Create a shareable package in a new directory
    New {
        /// Omit the directory for guided creation in a terminal
        directory: Option<PathBuf>,
        /// Choose the starter (default: command)
        #[arg(long, value_enum, requires = "directory")]
        template: Option<Template>,
    },
    /// Validate a package or YAML file without running commands or QML
    Check {
        #[arg(default_value = ".")]
        path: PathBuf,
        /// Temporarily override a declared setting (repeatable)
        #[arg(long, value_name = "KEY=VALUE")]
        set: Vec<String>,
    },
    /// Run a trusted widget in a separate bar until Ctrl+C
    Preview {
        #[arg(default_value = ".")]
        path: PathBuf,
        /// Temporarily override a declared setting (repeatable)
        #[arg(long, value_name = "KEY=VALUE")]
        set: Vec<String>,
        /// Include routine Quickshell logs
        #[arg(long)]
        verbose: bool,
    },
    /// Install a trusted package folder or HTTPS Git repository beside the layout
    Install {
        source: String,
        /// Choose an ID instead of using the folder or repository name
        #[arg(long = "as")]
        id: Option<String>,
        /// Follow a Git branch or tag
        #[arg(long = "ref")]
        reference: Option<String>,
        /// Fetch (including Git sources) and validate without installing
        #[arg(long)]
        dry_run: bool,
    },
    /// Refresh an installed widget from its recorded source
    Update {
        id: String,
        /// Switch to this Git branch or tag
        #[arg(long = "ref")]
        reference: Option<String>,
        /// Fetch and compare files and permissions without replacing the installed copy
        #[arg(long)]
        dry_run: bool,
    },
    /// Remove an unused package installed by Pleat
    #[command(alias = "uninstall")]
    Remove {
        id: String,
        /// Check for edits and layout references without removing files
        #[arg(long)]
        dry_run: bool,
    },
    /// List installed packages, their sources and local changes
    List {
        /// Show packages without references in the checked profiles
        #[arg(long)]
        unused: bool,
        /// Show packages with local edits
        #[arg(long)]
        modified: bool,
    },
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
    pub fn run(self, json: bool, config: Option<PathBuf>) -> Result<ExitCode> {
        ensure!(
            !json || matches!(self, Self::Check { .. } | Self::List { .. }),
            "--json requires widget check or widget list"
        );
        if !matches!(
            self,
            Self::New { .. } | Self::Check { .. } | Self::Preview { .. }
        ) {
            let layout = std::path::absolute(config.unwrap_or_else(layout::personal))?;
            return distribution::run(self, &layout, json);
        }
        ensure!(
            config.is_none(),
            "this operation takes a widget path directly, without --config"
        );
        let (path, overrides) = match &self {
            Self::New {
                directory,
                template,
            } => {
                let Some(directory) = directory else {
                    return guided();
                };
                create(
                    &std::path::absolute(directory)?,
                    template.unwrap_or(Template::Command),
                )?;
                return Ok(ExitCode::SUCCESS);
            }
            Self::Check { path, set } | Self::Preview { path, set, .. } => {
                (std::path::absolute(path)?, set)
            }
            _ => unreachable!(),
        };
        let mut result = widget_snapshot_with(&path, overrides);
        if !overrides.is_empty()
            && let Some(problem) = &result.rejected
        {
            result.outcome = Outcome::Error(format!(
                "Invalid setting '{}'\n  Expected   {}\n  Received   {}\n  Default    {}",
                problem.key,
                crate::terminal::constraints(&problem.spec),
                problem.received,
                problem.spec["default"]
            ));
        }
        if json {
            println!("{}", serde_json::to_string(&result)?);
            return Ok(ExitCode::from(
                matches!(result.outcome, Outcome::Error(_)) as u8
            ));
        }
        if let Outcome::Error(message) = &result.outcome {
            if message.contains("needs another widget") {
                let package = if path.is_file() {
                    path.parent().unwrap_or(&path)
                } else {
                    &path
                };
                let command = if package.join(tree::RECEIPT).exists() {
                    format!(
                        "update {}",
                        package.file_name().unwrap_or_default().to_string_lossy()
                    )
                } else {
                    format!(
                        "install {} --config path/to/pleat.yaml",
                        preview::quote(package)
                    )
                };
                anyhow::bail!(
                    "{message}\nStandalone checks cannot resolve popups supplied by a layout. Try pleat widget {command} --dry-run"
                );
            }
            anyhow::bail!("{message}");
        }
        let manifest = pleat::Manifest::read(&path)?;
        if let Self::Preview { verbose, .. } = &self {
            preview::intro(&manifest, &result, overrides);
            Installation::locate()?.preview(&result, &manifest.path, *verbose, overrides)?;
        } else {
            preview::check(&manifest, &result, overrides)?;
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
    if directory.is_dir() && !directory.is_symlink() && directory.join("widget.yaml").is_file() {
        anyhow::bail!(
            "{} already contains a widget. Try pleat widget preview {}",
            crate::terminal::path(directory),
            preview::quote(directory)
        );
    }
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
    pleat::validate_starter(&package)?;
    renameat_with(CWD, &package, CWD, directory, RenameFlags::NOREPLACE).with_context(|| {
        format!(
            "could not create {} without overwriting existing files",
            directory.display()
        )
    })?;
    println!(
        "Created {}\n\n  widget.yaml    Widget definition",
        crate::terminal::path(directory)
    );
    match template {
        Template::Command => (),
        Template::Popup => println!("  Panel.qml      Popup interface"),
        Template::Activity => println!("  Tally.qml      Activity and controls"),
    }
    println!(
        "\nTry it with pleat widget preview {}",
        preview::quote(directory)
    );
    Ok(())
}

fn guided() -> Result<ExitCode> {
    use std::io::{self, IsTerminal, Write};
    if !io::stdin().is_terminal() || !io::stdout().is_terminal() {
        eprintln!("Supply a directory in scripts, e.g. pleat widget new reading-note");
        return Ok(ExitCode::from(2));
    }
    fn ask(prompt: &str) -> Result<String> {
        print!("{prompt} ");
        io::stdout().flush()?;
        let mut input = String::new();
        ensure!(io::stdin().read_line(&mut input)? > 0, "Input closed");
        Ok(input.trim().to_owned())
    }
    let id = ask("Widget name (e.g. reading-note)")?;
    ensure!(
        valid_widget_id(&id),
        "Use a lowercase name with letters, digits and hyphens."
    );
    println!(
        "  1  Command    Run a command when clicked.
  2  Popup      Open a QML panel with a copy button.
  3  Activity   Add a counter beside the clock."
    );
    let template = loop {
        match ask("Template [1]")?.to_ascii_lowercase().as_str() {
            "" | "1" | "command" => break Template::Command,
            "2" | "popup" => break Template::Popup,
            "3" | "activity" => break Template::Activity,
            _ => println!("Choose 1, 2 or 3."),
        }
    };
    let directory = std::path::absolute(id)?;
    create(&directory, template)?;
    if matches!(
        ask("Preview now? [y/N]")?.to_ascii_lowercase().as_str(),
        "y" | "yes"
    ) {
        return Operation::Preview {
            path: directory,
            verbose: false,
            set: Vec::new(),
        }
        .run(false, None);
    }
    Ok(ExitCode::SUCCESS)
}

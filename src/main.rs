mod install;
mod integration;
mod launcher;
mod layout;
mod notifications;
mod release;
mod resources;
mod sonora;
mod state;
mod widget;
mod world_zones;

use anyhow::{Result, bail};
use clap::{CommandFactory, Parser, Subcommand, error::ErrorKind};
use pleat::{Definition, Outcome, entries, snapshot};
use std::{path::PathBuf, process::ExitCode};

#[derive(clap::ValueEnum, Clone)]
enum SchemaKind {
    Layout,
    Fragment,
    Widget,
}

#[derive(Subcommand)]
enum Action {
    /// Run in the foreground
    Run,
    /// Start the bar in the background
    Start,
    /// Install this copy for the current user
    Install,
    /// Manage optional desktop integrations
    Integration {
        operation: integration::Operation,
        target: integration::Target,
    },
    /// Update the installed copy from GitHub Releases
    Update,
    /// Remove the installed copy and keep your layout
    Uninstall,
    /// Create a personal layout if needed and print its path
    Init {
        /// Split a new layout into reusable files under parts/
        #[arg(long)]
        modular: bool,
    },
    /// Open your layout in VISUAL or EDITOR
    Edit,
    /// Print a JSON Schema for the YAML editor
    Schema { kind: SchemaKind },
    /// Validate the layout
    Check,
    /// List placed and available widgets
    Widgets,
    /// Create, check, preview and manage widget packages
    Widget {
        #[command(subcommand)]
        operation: widget::Operation,
    },
    /// Focus the dynamic island for keyboard navigation
    FocusIsland,
    /// Raise output volume by one bar step
    VolumeUp,
    /// Lower output volume by one bar step
    VolumeDown,
    /// Toggle output mute
    ToggleMute,
    /// Raise display brightness by one bar step
    BrightnessUp,
    /// Lower display brightness by one bar step
    BrightnessDown,
    /// Recheck the running bar's layout
    Reload,
    /// Show the running bar's state
    Status,
    /// Stop this copy of the bar
    Stop,
    #[command(hide = true)]
    NotificationFeed {
        #[arg(long)]
        metadata: bool,
    },
    #[command(hide = true)]
    WorldZones,
    #[command(hide = true)]
    ResourceFeed {
        #[arg(long, value_parser = ["cpu", "ram", "gpu"])]
        apps: Option<String>,
        #[arg(long)]
        gpu: bool,
    },
    #[command(hide = true)]
    SonoraQueue,
    #[command(hide = true)]
    SaveTimer {
        id: String,
        expected: String,
        next: String,
    },
}

/// Run Pleat independently of any other Quickshell configuration.
#[derive(Parser)]
#[command(version)]
struct Args {
    #[command(subcommand)]
    command: Option<Action>,
    #[arg(long, global = true)]
    config: Option<PathBuf>,
    /// Select a named profile or use base to skip machine overrides
    #[arg(long, global = true)]
    profile: Option<String>,
    /// Machine-readable output for check, widgets, widget check and widget list
    #[arg(long, global = true)]
    json: bool,
}

fn run(args: Args) -> Result<ExitCode> {
    use Action::*;
    let command = args.command.unwrap_or(Run);
    if let Widget { operation } = command {
        if args.profile.is_some() {
            bail!("widget commands do not take --profile");
        }
        return operation.run(args.json, args.config);
    }
    if args.profile.is_some() && !matches!(command, Run | Start | Check | Widgets) {
        bail!("--profile requires run, start, check or widgets");
    }
    let requested = args.profile.or_else(|| std::env::var("PLEAT_PROFILE").ok());
    let profile = requested.as_deref();
    if args.json && !matches!(command, Check | Widgets) {
        Args::command()
            .error(
                ErrorKind::ArgumentConflict,
                "--json requires check or widgets",
            )
            .exit()
    }
    if let Schema { kind } = command {
        let schema = match kind {
            SchemaKind::Layout => pleat::layout_schema(),
            SchemaKind::Fragment => pleat::fragment_schema(),
            SchemaKind::Widget => pleat::widget_schema(),
        };
        println!("{}", serde_json::to_string_pretty(&schema)?);
        return Ok(ExitCode::SUCCESS);
    }
    if let Integration { operation, target } = command {
        if args.config.is_some() {
            bail!("--config cannot be used to manage integrations");
        }
        integration::manage(operation, target)?;
        return Ok(ExitCode::SUCCESS);
    }
    if matches!(command, Install | Update | Uninstall) {
        if args.config.is_some() {
            bail!("--config cannot be used to manage an installation");
        }
        let local = install::Local::locate()?;
        match command {
            Install => local.install(&launcher::Installation::locate()?)?,
            Update => local.update()?,
            Uninstall => local.uninstall()?,
            _ => unreachable!(),
        }
        return Ok(ExitCode::SUCCESS);
    }
    if let ResourceFeed { apps, gpu } = command {
        resources::stream(apps.as_deref(), gpu)?;
        return Ok(ExitCode::SUCCESS);
    }
    let installation = launcher::Installation::locate()?;
    match command {
        SaveTimer { id, expected, next } => {
            return state::save_timer(&id, &expected, &next);
        }
        WorldZones => return world_zones::print_catalog(),
        SonoraQueue => return sonora::print_queue(),
        NotificationFeed { metadata } => return notifications::print_feed(metadata),
        Stop => return Err(installation.stop().into()),
        Status => return Err(installation.call("status").into()),
        FocusIsland => return Err(installation.call("focusIsland").into()),
        VolumeUp => return Err(installation.adjust("volumeUp").into()),
        VolumeDown => return Err(installation.adjust("volumeDown").into()),
        ToggleMute => return Err(installation.adjust("toggleMute").into()),
        BrightnessUp => return Err(installation.adjust("brightnessUp").into()),
        BrightnessDown => return Err(installation.adjust("brightnessDown").into()),
        Reload => return Err(installation.call("reload").into()),
        _ => {}
    }
    let defaults = &installation.defaults;
    let personal = layout::personal();
    if matches!(command, Init { .. } | Edit) {
        let path = args.config.as_deref().unwrap_or(&personal);
        let modular = matches!(command, Init { modular: true });
        if layout::create(path, defaults, modular)? && path == personal {
            installation.refresh_layout();
        }
        if matches!(command, Edit) {
            return layout::edit(path);
        }
        println!("{}", path.display());
        return Ok(ExitCode::SUCCESS);
    }
    let fallback = args.config.is_none() && !personal.is_file();
    let path = std::path::absolute(if fallback {
        defaults.join("pleat.yaml")
    } else {
        args.config.unwrap_or_else(|| personal.clone())
    })?;
    if matches!(command, Widgets) {
        // The active layout's directory always wins. Before init, also
        // discover personal packages absent from the bundled catalogue.
        let secondary = if fallback {
            personal.parent().unwrap_or(defaults)
        } else {
            defaults
        };
        let entries = entries(&path, secondary, profile)?;
        if args.json {
            println!("{}", serde_json::to_string(&entries)?);
        } else {
            for entry in &entries {
                let id = &entry.id;
                let state = match (entry.placed, entry.activity) {
                    (true, _) => "placed",
                    (false, true) => "activity",
                    (false, false) => "available",
                };
                print!("{id:<20} {state:<10} ");
                match &entry.definition {
                    Definition::Resolved {
                        path,
                        definition_id,
                        metadata,
                        setting_definitions,
                        ..
                    } => {
                        if definition_id != id {
                            print!("uses {definition_id}  ");
                        }
                        if let Some(info) = metadata {
                            for key in ["name", "version"] {
                                if let Some(text) = info.get(key).and_then(|v| v.as_str()) {
                                    print!("{}  ", text.escape_debug());
                                }
                            }
                        }
                        if !setting_definitions.is_empty() {
                            let names = setting_definitions
                                .keys()
                                .map(String::as_str)
                                .collect::<Vec<_>>();
                            print!("settings [{}]  ", names.join(", "));
                        }
                        println!("{}", path.display());
                    }
                    Definition::Invalid { error } => println!("{error}"),
                }
            }
        }
        let failed = entries
            .iter()
            .any(|e| matches!(e.definition, Definition::Invalid { .. }));
        return Ok(ExitCode::from(failed as u8));
    }
    let result = snapshot(&path, defaults, profile);
    if args.json {
        println!("{}", serde_json::to_string(&result)?);
        return Ok(ExitCode::from(
            matches!(result.outcome, Outcome::Error(_)) as u8
        ));
    }
    let config = match &result.outcome {
        Outcome::Config(config) => config,
        Outcome::Error(error) => bail!("{error}"),
    };
    if matches!(command, Check) {
        let ids = config
            .widgets
            .iter()
            .map(|w| w.id.as_str())
            .collect::<Vec<_>>();
        if let Some(name) = &config.profile {
            println!("Profile {name}");
        }
        if ids.is_empty() {
            println!("{}: layout valid", path.display());
        } else {
            println!("{}: {}", path.display(), ids.join(", "));
        }
        return Ok(ExitCode::SUCCESS);
    }
    installation.launch(&result, matches!(command, Start), fallback, profile)?;
    Ok(ExitCode::SUCCESS)
}

fn main() -> ExitCode {
    run(Args::parse()).unwrap_or_else(|error| {
        eprintln!("pleat: {error:#}");
        ExitCode::FAILURE
    })
}

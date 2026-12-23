mod ai_usage;
mod cli;
mod install;
mod integration;
mod launcher;
mod layout;
mod notifications;
mod quick_access;
mod recording;
mod release;
mod resources;
mod sonora;
mod state;
mod terminal;
mod weather;
mod widget;
mod world_zones;

use anyhow::{Result, bail};
use clap::{Parser, Subcommand};
use pleat::{Definition, Outcome, entries, snapshot};
use std::{path::PathBuf, process::ExitCode};

#[derive(clap::ValueEnum, Clone)]
enum SchemaKind {
    Layout,
    Fragment,
    Widget,
}

#[derive(Subcommand)]
enum Lookup {
    /// Inspect an instance or definition
    Show { id: String },
}

#[derive(Subcommand)]
enum Action {
    /// Run in the foreground
    Run,
    /// Start the bar in the background
    Start,
    /// Install this copy for the current user
    Install,
    /// Link the bundled pleat-widget agent skill or remove the link
    Skill {
        #[command(subcommand)]
        operation: install::Skill,
    },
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
    Widgets {
        #[command(subcommand)]
        operation: Option<Lookup>,
    },
    /// Create, check, preview and manage widget packages
    #[command(override_help = "Usage: pleat widget <COMMAND>

Development
  new        Create a widget from a template or follow the prompts
  check      Inspect a definition without running it
  preview    Run a trusted widget in a separate bar

Lookup
  show       Inspect a definition or instance by ID

Package management
  install    Copy a folder or fetch an HTTPS Git repository
  list       List managed packages, usage and local edits
  update     Refresh a package from its source
  remove     Remove an unused package

Package changes check all available profiles in the selected layout.

Examples
  pleat widget new reading-note --template popup
  pleat widget preview reading-note --set message='Read one page'
  pleat widget show timer
  pleat widget install ./reading-note
  pleat widget update reading-note --dry-run
  pleat widget list --unused --modified

Use pleat widget <COMMAND> --help for options.")]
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
    PreviewLog {
        manifest: PathBuf,
        #[arg(long)]
        verbose: bool,
    },
    #[command(hide = true)]
    NotificationFeed {
        #[arg(long)]
        metadata: bool,
    },
    #[command(hide = true)]
    QuickAccess {
        #[arg(long)]
        appearance: bool,
    },
    #[command(hide = true)]
    WorldZones,
    #[command(hide = true)]
    AiUsageFeed,
    #[command(hide = true)]
    RecordingFeed {
        #[arg(long)]
        stop: Option<String>,
    },
    #[command(hide = true)]
    WeatherCities { name: String },
    #[command(hide = true)]
    WeatherForecast {
        #[arg(allow_negative_numbers = true)]
        latitude: f64,
        #[arg(allow_negative_numbers = true)]
        longitude: f64,
    },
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
    /// Use this layout file instead of the personal or bundled layout
    #[arg(long, global = true)]
    config: Option<PathBuf>,
    /// Select a named profile or use base to skip machine overrides
    #[arg(long, global = true)]
    profile: Option<String>,
    /// Print machine-readable JSON
    #[arg(long, global = true)]
    json: bool,
    #[arg(long, hide = true, global = true)]
    runtime_report: bool,
}

fn run(args: Args) -> Result<ExitCode> {
    use Action::*;
    let command = match args.command.unwrap_or(Run) {
        Widget {
            operation: widget::Operation::Show { id },
        } => Widgets {
            operation: Some(Lookup::Show { id }),
        },
        action => action,
    };
    if let PreviewLog { manifest, verbose } = command {
        widget::preview::log(&manifest, verbose)?;
        return Ok(ExitCode::SUCCESS);
    }
    if let Widget { operation } = command {
        return operation.run(args.json, args.config, args.runtime_report);
    }
    let flag = args.profile.is_some();
    let requested = args.profile.or_else(|| std::env::var("PLEAT_PROFILE").ok());
    let profile = requested.as_deref();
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
        integration::manage(operation, target)?;
        return Ok(ExitCode::SUCCESS);
    }
    if matches!(command, Install | Update | Uninstall | Skill { .. }) {
        let local = install::Local::locate()?;
        match command {
            Install => local.install(&launcher::Installation::locate()?)?,
            Skill { operation } => local.skill(operation)?,
            Update => local.update()?,
            Uninstall => local.uninstall()?,
            _ => unreachable!(),
        }
        return Ok(ExitCode::SUCCESS);
    }
    if let RecordingFeed { stop } = command {
        recording::run(stop.as_deref())?;
        return Ok(ExitCode::SUCCESS);
    }
    if matches!(command, AiUsageFeed) {
        ai_usage::stream()?;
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
        WeatherCities { name } => return weather::print_cities(&name),
        WeatherForecast {
            latitude,
            longitude,
        } => return weather::print_forecast(latitude, longitude),
        QuickAccess { appearance } => return quick_access::print_catalog(appearance),
        WorldZones => return world_zones::print_catalog(),
        SonoraQueue => return sonora::print_queue(),
        NotificationFeed { metadata } => return notifications::print_feed(metadata),
        Status if args.json || !std::io::IsTerminal::is_terminal(&std::io::stdout()) => {
            return Err(installation.call("status").into());
        }
        Stop | Reload | Status => {
            let Some(bar) = installation.running()? else {
                eprintln!("Pleat is not running.");
                return Ok(ExitCode::from(255));
            };
            match command {
                Stop => {
                    let code = bar.stop()?;
                    if code == ExitCode::SUCCESS {
                        println!("Stopped Pleat.");
                    }
                    return Ok(code);
                }
                Status => terminal::status(&bar.summary()?),
                Reload => terminal::reload(&bar.reload()?),
                _ => unreachable!(),
            }
            return Ok(ExitCode::SUCCESS);
        }
        FocusIsland => return Err(installation.call("focusIsland").into()),
        VolumeUp => return Err(installation.adjust("volumeUp").into()),
        VolumeDown => return Err(installation.adjust("volumeDown").into()),
        ToggleMute => return Err(installation.adjust("toggleMute").into()),
        BrightnessUp => return Err(installation.adjust("brightnessUp").into()),
        BrightnessDown => return Err(installation.adjust("brightnessDown").into()),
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
    let explicit = args.config.is_some() || profile.is_some();
    let fallback = args.config.is_none() && !personal.is_file();
    let path = std::path::absolute(if fallback {
        defaults.join("pleat.yaml")
    } else {
        args.config.unwrap_or_else(|| personal.clone())
    })?;
    if let Widgets { operation } = command {
        // The active layout's directory always wins. Before init, also
        // discover personal packages absent from the bundled catalogue.
        let secondary = if fallback {
            personal.parent().unwrap_or(defaults)
        } else {
            defaults
        };
        if let Some(Lookup::Show { id }) = operation {
            let detail = pleat::lookup(&path, secondary, profile, &id);
            let packages = if fallback { &personal } else { &path };
            return widget::lookup::show(&id, detail, packages, defaults);
        }
        if !args.json {
            let listing = pleat::catalogue(&path, secondary, profile)?;
            widget::lookup::list(&listing, defaults);
            return Ok(ExitCode::from(listing.failed as u8));
        }
        let entries = entries(&path, secondary, profile)?;
        println!("{}", serde_json::to_string(&entries)?);
        let failed = entries
            .iter()
            .any(|e| matches!(e.definition, Definition::Invalid { .. }));
        return Ok(ExitCode::from(failed as u8));
    }
    if matches!(command, Start) {
        terminal::started(&installation.start(&path, fallback, profile, explicit)?);
        return Ok(ExitCode::SUCCESS);
    }
    if matches!(command, Check) && !args.json {
        let report = &pleat::check_layout(&path, defaults, profile);
        let origin = if flag {
            "--profile"
        } else if profile.is_some() {
            "PLEAT_PROFILE"
        } else if report.profile.as_deref().is_some_and(|name| name != "base") {
            "hostname match"
        } else {
            "fallback"
        };
        terminal::diagnostics(&path, defaults, report, origin);
        if !report.errors.is_empty() {
            return Ok(ExitCode::FAILURE);
        }
        terminal::check(&path, report, origin);
        return Ok(ExitCode::SUCCESS);
    }
    let result = snapshot(&path, defaults, profile);
    if args.json {
        if args.runtime_report {
            println!(
                "{}",
                serde_json::to_string(&result.runtime_report(terminal::diagnostic))?
            );
        } else {
            println!("{}", serde_json::to_string(&result)?);
        }
        return Ok(ExitCode::from(
            matches!(result.outcome, Outcome::Error(_)) as u8
        ));
    }
    if let Outcome::Error(error) = &result.outcome {
        bail!("{error}")
    }
    installation.launch(&result, fallback, profile)?;
    Ok(ExitCode::SUCCESS)
}

fn main() -> ExitCode {
    cli::parse().and_then(run).unwrap_or_else(|error| {
        terminal::error(&error);
        ExitCode::FAILURE
    })
}

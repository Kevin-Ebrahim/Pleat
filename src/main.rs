mod install;
mod integration;
mod launcher;
mod layout;
mod notifications;
mod release;
mod sonora;
mod state;
mod terminal;
mod widget;
mod world_zones;

use anyhow::{Result, bail};
use clap::{CommandFactory, FromArgMatches, Parser, Subcommand, error::ErrorKind};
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
    #[command(override_help = "Usage: pleat widget <COMMAND>

Development
  new        Create a widget from a template
  check      Inspect a definition without running it
  preview    Run a trusted widget in a separate bar

Package management
  install    Copy a folder or fetch an HTTPS Git repository
  list       List managed packages and local edits
  update     Refresh a package from its source
  remove     Remove an unused package

Package changes check all available profiles in the selected layout.

Examples
  pleat widget new reading-note --template popup
  pleat widget preview reading-note
  pleat widget install ./reading-note
  pleat widget update reading-note --dry-run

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
    NotificationFeed {
        #[arg(long)]
        metadata: bool,
    },
    #[command(hide = true)]
    WorldZones,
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
    let flag = args.profile.is_some();
    let requested = args.profile.or_else(|| std::env::var("PLEAT_PROFILE").ok());
    let profile = requested.as_deref();
    if args.json && !matches!(command, Check | Widgets | Status) {
        Args::command()
            .error(
                ErrorKind::ArgumentConflict,
                "--json requires check, widgets or status",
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
    let installation = launcher::Installation::locate()?;
    match command {
        SaveTimer { id, expected, next } => {
            return state::save_timer(&id, &expected, &next);
        }
        WorldZones => return world_zones::print_catalog(),
        SonoraQueue => return sonora::print_queue(),
        NotificationFeed { metadata } => return notifications::print_feed(metadata),
        Stop => return installation.stop(),
        Status if !args.json && std::io::IsTerminal::is_terminal(&std::io::stdout()) => {
            return installation.status();
        }
        Status => return Err(installation.call("status").into()),
        FocusIsland => return Err(installation.call("focusIsland").into()),
        VolumeUp => return Err(installation.adjust("volumeUp").into()),
        VolumeDown => return Err(installation.adjust("volumeDown").into()),
        ToggleMute => return Err(installation.adjust("toggleMute").into()),
        BrightnessUp => return Err(installation.adjust("brightnessUp").into()),
        BrightnessDown => return Err(installation.adjust("brightnessDown").into()),
        Reload => return installation.reload(),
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
                        println!("{}", terminal::path(path));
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
        if args.runtime_report
            && let Some(rejected) = &result.rejected
        {
            let mut response = serde_json::to_value(&result)?;
            response["rejected"] = serde_json::to_value(rejected)?;
            println!("{response}");
        } else {
            println!("{}", serde_json::to_string(&result)?);
        }
        return Ok(ExitCode::from(
            matches!(result.outcome, Outcome::Error(_)) as u8
        ));
    }
    if matches!(command, Check) {
        let report = pleat::inspect(&path, defaults, profile)?;
        if !report.missing.is_empty() {
            for id in &report.missing {
                eprintln!("Missing definition '{id}'");
                for r in report.references.iter().filter(|r| r.definition == *id) {
                    eprintln!(
                        "  {}:{}  {}  {}",
                        terminal::path(&r.site.file),
                        r.site.line,
                        r.instance,
                        r.placement
                    );
                }
                if let Some(message) = report
                    .errors
                    .values()
                    .find(|e| e.contains(&format!("Unknown definition '{id}'")))
                {
                    terminal::error(message);
                }
            }
            bail!(
                "Install each missing package with `pleat widget install <folder-or-https-url> --config '{}'`",
                path.display()
            );
        }
        if let Some(problem) = &result.rejected {
            bail!(
                "{} received {}. Expected {}.",
                problem.site,
                problem.received,
                terminal::constraints(&problem.spec)
            );
        }
        if let Outcome::Error(error) = &result.outcome {
            bail!("{error}")
        }
        let origin = if flag {
            "--profile"
        } else if profile.is_some() {
            "PLEAT_PROFILE"
        } else if report.profile.as_deref().is_some_and(|name| name != "base") {
            "hostname match"
        } else {
            "fallback"
        };
        terminal::check(&path, &report, origin);
        return Ok(ExitCode::SUCCESS);
    }
    if let Outcome::Error(error) = &result.outcome {
        bail!("{error}")
    }
    installation.launch(&result, matches!(command, Start), fallback, profile)?;
    Ok(ExitCode::SUCCESS)
}

// Keep global flag placement compatible with existing shortcuts. Clap copies
// globals into every subcommand during build, including commands that reject them.
fn parse() -> Args {
    let cmd = Args::command();
    let globals = cmd
        .get_arguments()
        .filter(|arg| arg.is_global_set())
        .cloned()
        .collect::<Vec<_>>();
    let options = |cmd: clap::Command, config: bool, profile: bool, json: bool| {
        cmd.args(globals.iter().cloned().map(|arg| {
            let visible = match arg.get_id().as_str() {
                "config" => config,
                "profile" => profile,
                "json" => json,
                _ => false,
            };
            arg.hide(!visible)
        }))
    };
    let cmd = cmd.mut_subcommands(|cmd| match cmd.get_name() {
        "help" => cmd,
        "run" | "start" => options(cmd, true, true, false),
        "check" | "widgets" => options(cmd, true, true, true),
        "edit" | "init" => options(cmd, true, false, false),
        "status" => options(cmd, false, false, true),
        "widget" => cmd.mut_subcommands(|sub| match sub.get_name() {
            "help" => sub,
            "new" | "preview" => options(sub, false, false, false),
            "check" => options(sub, false, false, true),
            "list" => options(sub, true, false, true),
            _ => options(sub, true, false, false),
        }),
        _ => options(cmd, false, false, false),
    });
    Args::from_arg_matches(&cmd.get_matches()).unwrap_or_else(|e| e.exit())
}

fn main() -> ExitCode {
    run(parse()).unwrap_or_else(|error| {
        terminal::error(&format!("{error:#}"));
        ExitCode::FAILURE
    })
}

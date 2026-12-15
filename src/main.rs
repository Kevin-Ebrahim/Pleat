mod launcher;
mod notifications;
mod world_zones;

use anyhow::{Result, bail};
use clap::{CommandFactory, Parser, ValueEnum, error::ErrorKind};
use pleat::{Definition, Outcome, entries, snapshot, xdg};
use std::{path::PathBuf, process::ExitCode};

#[derive(Clone, Copy, ValueEnum)]
enum Action {
    Run,
    Start,
    Check,
    Widgets,
    Reload,
    Status,
    Stop,
    #[value(hide = true)]
    NotificationFeed,
    #[value(hide = true)]
    WorldZones,
}

/// Run Pleat independently of any other Quickshell configuration.
#[derive(Parser)]
struct Args {
    #[arg(value_enum, default_value = "run")]
    command: Action,
    #[arg(long)]
    config: Option<PathBuf>,
    /// Machine-readable output for check and widgets
    #[arg(long)]
    json: bool,
}

fn run(args: Args) -> Result<ExitCode> {
    use Action::*;
    if args.json && !matches!(args.command, Check | Widgets) {
        Args::command()
            .error(
                ErrorKind::ArgumentConflict,
                "--json requires check or widgets",
            )
            .exit()
    }
    let installation = launcher::Installation::locate()?;
    match args.command {
        WorldZones => return world_zones::print_catalog(),
        NotificationFeed => return notifications::print_feed(),
        Stop => return Err(installation.stop().into()),
        Status => return Err(installation.call("status").into()),
        Reload => return Err(installation.call("reload").into()),
        _ => {}
    }
    let defaults = &installation.defaults;
    let path = std::path::absolute(args.config.unwrap_or_else(|| {
        let user = xdg("XDG_CONFIG_HOME", ".config").join("pleat/pleat.yaml");
        if user.is_file() {
            user
        } else {
            defaults.join("pleat.yaml")
        }
    }))?;
    if matches!(args.command, Widgets) {
        let entries = entries(&path, defaults)?;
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
                    Definition::Resolved { path, .. } => println!("{}", path.display()),
                    Definition::Invalid { error } => println!("{error}"),
                }
            }
        }
        let failed = entries
            .iter()
            .any(|e| matches!(e.definition, Definition::Invalid { .. }));
        return Ok(ExitCode::from(failed as u8));
    }
    let result = snapshot(&path, defaults);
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
    if matches!(args.command, Check) {
        let ids = config
            .widgets
            .iter()
            .map(|w| w.id.as_str())
            .collect::<Vec<_>>();
        println!("{}: {}", path.display(), ids.join(", "));
        return Ok(ExitCode::SUCCESS);
    }
    installation.launch(&result, matches!(args.command, Start))?;
    Ok(ExitCode::SUCCESS)
}

fn main() -> ExitCode {
    run(Args::parse()).unwrap_or_else(|error| {
        eprintln!("pleat: {error:#}");
        ExitCode::FAILURE
    })
}

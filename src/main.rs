use anyhow::{Context, Result, bail};
use clap::{CommandFactory, Parser, ValueEnum, error::ErrorKind};
use pleat::{Definition, Outcome, entries, snapshot, xdg};
use std::{
    env,
    os::unix::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
};

#[derive(Clone, Copy, ValueEnum)]
enum Action {
    Run,
    Start,
    Check,
    Widgets,
    Reload,
    Status,
    Stop,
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
    let executable = env::current_exe()?;
    // A packaged binary can live alongside config/ and native/. Cargo builds
    // use this checkout even when the target directory lives elsewhere.
    let parent = executable
        .parent()
        .context("missing executable directory")?;
    let root = if parent.join("native/shell.qml").is_file() {
        parent
    } else {
        Path::new(env!("CARGO_MANIFEST_DIR"))
    };
    let shell = root.join("native");
    let defaults = root.join("config");
    let mut qs = Command::new("qs");
    match args.command {
        Stop => return Err(qs.args(["kill", "-p"]).arg(shell).exec().into()),
        Status | Reload => {
            let method = if matches!(args.command, Status) {
                "status"
            } else {
                "reload"
            };
            return Err(qs
                .args(["ipc", "-p"])
                .arg(shell)
                .args(["call", "pleat", method])
                .exec()
                .into());
        }
        _ => {}
    }
    let path = std::path::absolute(args.config.unwrap_or_else(|| {
        let user = xdg("XDG_CONFIG_HOME", ".config").join("pleat/pleat.yaml");
        if user.is_file() {
            user
        } else {
            defaults.join("pleat.yaml")
        }
    }))?;
    if matches!(args.command, Widgets) {
        let entries = entries(&path, &defaults)?;
        if args.json {
            println!("{}", serde_json::to_string(&entries)?);
        } else {
            for entry in &entries {
                let id = &entry.id;
                let state = if entry.placed { "placed" } else { "available" };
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
    let result = snapshot(&path, &defaults);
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
    if matches!(args.command, Start) {
        qs.arg("-d");
    }
    Err(qs
        .env("PLEAT_SNAPSHOT", serde_json::to_string(&result)?)
        .env("PLEAT_EXECUTABLE", executable)
        .args(["-n", "-p"])
        .arg(shell)
        .exec()
        .into())
}

fn main() -> ExitCode {
    run(Args::parse()).unwrap_or_else(|error| {
        eprintln!("pleat: {error:#}");
        ExitCode::FAILURE
    })
}

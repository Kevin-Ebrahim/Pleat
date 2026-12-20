use crate::Args;
use anyhow::{Result, ensure};
use clap::{Command, CommandFactory, FromArgMatches, error::ErrorKind};

// Globals can precede the command, so both help and validation need the
// complete command path, including the implicit run when it is omitted.
fn supported(command: &str, operation: Option<&str>) -> &'static [&'static str] {
    match (command, operation) {
        ("run" | "start", _) | ("widget" | "widgets", Some("show")) => &["config", "profile"],
        ("check" | "widgets", None) => &["config", "profile", "json"],
        ("edit" | "init", _) => &["config"],
        ("status", _) | ("widget", Some("check")) => &["json"],
        ("widget", Some("list")) => &["config", "json"],
        ("widget", Some("install" | "update" | "remove")) => &["config"],
        _ => &[],
    }
}

fn command() -> Command {
    let root = Args::command();
    let globals = root
        .get_arguments()
        .filter(|a| a.is_global_set())
        .cloned()
        .collect::<Vec<_>>();
    let scope = |cmd: Command, flags: &[&str]| {
        cmd.args(globals.iter().cloned().map(|arg| {
            let visible = flags.contains(&arg.get_id().as_str());
            arg.hide(!visible)
        }))
    };
    root.mut_arg("json", |arg| {
        arg.help("Print JSON for check, status, widgets, widget check or widget list")
    })
    .mut_subcommands(|cmd| {
        let name = cmd.get_name().to_owned();
        let cmd = cmd.mut_subcommands(|sub| {
            let flags = supported(&name, Some(sub.get_name()));
            scope(sub, flags)
        });
        scope(cmd, supported(&name, None))
    })
}

pub(super) fn parse() -> Result<Args> {
    let matches = command().get_matches();
    let (name, operation) = matches
        .subcommand()
        .map(|(name, sub)| (name, sub.subcommand_name()))
        .unwrap_or(("run", None));
    let flags = supported(name, operation);
    let args = Args::from_arg_matches(&matches).unwrap_or_else(|e| e.exit());
    // Only a bare widget new can omit its directory and enter the guide.
    if let Some(crate::Action::Widget {
        operation: crate::widget::Operation::New {
            directory: None, ..
        },
    }) = &args.command
        && (args.json || args.config.is_some() || args.profile.is_some() || args.runtime_report)
    {
        command()
            .error(
                ErrorKind::ArgumentConflict,
                "guided widget creation does not accept global flags. Run `pleat widget new` without options",
            )
            .exit();
    }
    let label = operation.map_or_else(|| name.to_owned(), |op| format!("{name} {op}"));
    ensure!(
        args.profile.is_none() || flags.contains(&"profile"),
        "{label} does not take --profile"
    );
    ensure!(
        args.config.is_none() || flags.contains(&"config"),
        "{label} does not take --config"
    );
    ensure!(
        !args.runtime_report
            || (args.json && (name == "check" || (name == "widget" && operation == Some("check")))),
        "--runtime-report requires check --json"
    );
    if args.json && !flags.contains(&"json") {
        let message = format!("{label} does not take --json");
        if name == "widget" && operation != Some("show") {
            anyhow::bail!(message);
        }
        command().error(ErrorKind::ArgumentConflict, message).exit()
    }
    Ok(args)
}

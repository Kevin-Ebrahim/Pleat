use super::{Mode, Template, WidgetInput, create};
use anyhow::{Context, Result};
use clap::ValueEnum;
use pleat::valid_widget_id;
use std::{
    io::{self, IsTerminal, Write},
    process::ExitCode,
};

pub(super) fn run(default: Template) -> Result<ExitCode> {
    // A terminal can also belong to a foreground job other than ours.
    let background = rustix::termios::tcgetpgrp(io::stdin())
        .is_ok_and(|foreground| foreground != rustix::process::getpgrp());
    if background || !io::stdin().is_terminal() || !io::stdout().is_terminal() {
        eprintln!(
            "Run in a foreground terminal or supply a directory, e.g. pleat widget new reading-note"
        );
        return Ok(ExitCode::from(2));
    }

    let path = std::path::absolute(name()?)?;
    create(&path, template(default)?)?;
    if !preview()? {
        return Ok(ExitCode::SUCCESS);
    }
    WidgetInput {
        path,
        set: Vec::new(),
    }
    .run(Mode::Preview { verbose: false })
}

fn ask(prompt: &str) -> Result<Option<String>> {
    print!("{prompt} ");
    io::stdout().flush()?;
    let mut line = String::new();
    if io::stdin().read_line(&mut line)? == 0 {
        println!();
        return Ok(None);
    }
    Ok(Some(line.trim().to_owned()))
}

fn required(prompt: &str) -> Result<String> {
    ask(prompt)?.context("Input closed before creating the widget")
}

fn name() -> Result<String> {
    loop {
        let name = required("Widget name (e.g. reading-note)")?;
        if valid_widget_id(&name) {
            return Ok(name);
        }
        println!("Use lowercase letters, digits and hyphens. Start with a letter or digit.");
    }
}

fn template(default: Template) -> Result<Template> {
    let templates = Template::value_variants();
    for (index, template) in templates.iter().enumerate() {
        let value = template
            .to_possible_value()
            .context("missing template name")?;
        let help = value.get_help().context("missing template description")?;
        println!("  {}  {:<10} {help}", index + 1, value.get_name());
    }

    let value = default
        .to_possible_value()
        .context("missing default template")?;
    let prompt = format!("Template [{}]", value.get_name());
    loop {
        let answer = required(&prompt)?;
        if answer.is_empty() {
            return Ok(default);
        }
        if let Ok(template) = Template::from_str(&answer, true) {
            return Ok(template);
        }
        if let Ok(number) = answer.parse::<usize>()
            && (1..=templates.len()).contains(&number)
        {
            return Ok(templates[number - 1]);
        }
        println!("Choose a template by name or number.");
    }
}

fn preview() -> Result<bool> {
    while let Some(answer) = ask("Preview now? [y/N]")? {
        match answer.to_ascii_lowercase().as_str() {
            "" | "n" | "no" => return Ok(false),
            "y" | "yes" => return Ok(true),
            _ => println!("Answer yes or no."),
        }
    }
    Ok(false)
}

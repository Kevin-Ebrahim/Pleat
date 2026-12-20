use crate::terminal::{self, constraints, heading, path, value};
use anyhow::{Result, bail};
use pleat::{Definition, Inspection, Listing, Origin, ReferenceKind, Site};
use std::{path::Path, process::ExitCode};

fn roles(report: &Inspection, id: &str, definition: &str) -> String {
    let mut roles = report
        .placements_of(id)
        .chain(report.incoming_shortcuts(id))
        .filter(|r| r.definition == definition)
        .map(|r| match &r.kind {
            ReferenceKind::Button { island, .. } => {
                format!("{} ({})", terminal::reference(r), island.escape_debug())
            }
            _ => terminal::reference(r),
        })
        .collect::<Vec<_>>();
    if roles.is_empty() {
        roles.push("unplaced".into());
    }
    if report.problems_for(id).next().is_some() {
        roles.push("invalid".into());
    }
    roles.join(", ")
}

fn summary(id: &str, metadata: Option<&serde_json::Map<String, serde_json::Value>>) -> String {
    let mut line = id.to_owned();
    if let Some(info) = metadata {
        for key in ["name", "version"] {
            if let Some(text) = info.get(key) {
                line.push_str("  ");
                line.push_str(&value(text));
            }
        }
    }
    line
}

pub fn list(listing: &Listing, defaults: &Path) {
    let report = &listing.inspection;
    let mut used = Vec::new();
    let mut saved = Vec::new();
    for (id, definition) in report.instance_names() {
        let metadata = report
            .instances
            .get(id)
            .filter(|i| i.definition == id)
            .and_then(|i| i.metadata.as_ref());
        let name = summary(definition, metadata);
        let row = format!("{id:<20} {name:<16} {}", roles(report, id, definition));
        if report.requires_provider(id) {
            used.push(row);
        } else {
            saved.push(row);
        }
    }
    let mut local = Vec::new();
    let mut bundled = Vec::new();
    let mut invalid = Vec::new();
    for (id, definition) in &listing.available {
        match definition {
            Definition::Resolved { path, metadata, .. } => {
                let line = summary(id, metadata.as_ref());
                if path.starts_with(defaults.join("widgets")) {
                    bundled.push(line);
                } else {
                    local.push(line);
                }
            }
            Definition::Invalid { error } => {
                invalid.push(format!("{id}  {}", terminal::diagnostic(error)))
            }
        }
    }
    for (label, rows) in [
        ("In use", used),
        ("Unplaced instances", saved),
        ("Local definitions", local),
        ("Bundled definitions", bundled),
        ("Invalid definitions", invalid),
    ] {
        if !rows.is_empty() {
            println!("{}", heading(label));
            for row in rows {
                println!("  {row}");
            }
        }
    }
    for problem in &report.errors {
        terminal::print_error(&terminal::diagnostic(problem));
    }
}

fn site(at: &Site) -> String {
    format!("{}:{}", path(&at.file), at.line)
}

fn describe(definition: &Definition) {
    let Definition::Resolved {
        path: file,
        definition_id: id,
        metadata,
        setting_definitions,
        settings,
    } = definition
    else {
        return;
    };
    let metadata = metadata.as_ref();
    let meta = |k: &str| metadata.and_then(|m| m.get(k)).map(value);
    let name = meta("name").unwrap_or_else(|| id.clone());
    print!("{}", heading(&name));
    if let Some(v) = meta("version") {
        print!(" {v}")
    }
    if let Some(v) = meta("author") {
        print!(" by {v}")
    }
    println!();
    if let Some(v) = meta("description") {
        println!("{v}")
    }
    if let Some(data) = metadata {
        for (k, v) in data {
            if !matches!(k.as_str(), "name" | "version" | "author" | "description") {
                println!("{k:<13}{}", value(v))
            }
        }
    }
    println!(
        "ID           {}\nDefinition   {}\nType         {}",
        id,
        path(file),
        settings.kind()
    );
    if !setting_definitions.is_empty() {
        println!("\nSettings");
        for (key, spec) in setting_definitions {
            println!(
                "  {key:<14} {}    default {}",
                constraints(spec),
                value(&spec["default"])
            );
            if let Some(description) = spec.get("description") {
                println!("                 {}", value(description))
            }
        }
    }
}

fn instance(report: &Inspection, id: &str, definition: &str) {
    println!(
        "{}\nDefinition   {}\nPlacement    {}",
        heading(&format!("Instance · {id}")),
        definition,
        roles(report, id, definition)
    );
    let Some(item) = report.instances.get(id) else {
        return;
    };
    if !item.overrides.is_empty() {
        println!("\nOverrides");
        for (key, val) in &item.overrides {
            println!("  {key:<14} {}", value(val));
        }
    }
    if !item.settings.is_empty() {
        println!("\nSettings");
        for (key, val) in &item.settings {
            let origin = match &item.origins[key] {
                Origin::Default => "default".into(),
                Origin::Reset(at) => format!("default (reset at {})", site(at)),
                Origin::Override(at) => site(at),
            };
            println!("  {key:<14} {:<12} {origin}", value(val));
        }
    }
}

pub fn show(layout: &Path, defaults: &Path, profile: Option<&str>, id: &str) -> Result<ExitCode> {
    let (report, definition) = pleat::lookup(layout, defaults, profile, id)?;
    let instances = report.instance_names();
    let selected = instances.get(id);
    if let Some(target) = selected {
        instance(&report, id, target);
    }
    let users = report.users_of(id);
    let mut failed = false;
    let problems: Vec<_> = report.problems_for(id).map(terminal::diagnostic).collect();
    match &definition {
        Some(Definition::Invalid { error }) => {
            let message = terminal::diagnostic(error);
            if report
                .instances
                .get(id)
                .is_some_and(|item| item.definition == id)
            {
                eprintln!("Warning: '{id}' needs layout overrides. Definition defaults: {message}");
            } else if !problems.contains(&message) {
                terminal::print_error(&format!("Definition '{id}': {message}"));
                failed = true;
            }
        }
        Some(definition) => {
            if selected.is_some() {
                println!("\nDefinition · {id}");
            }
            describe(definition);
        }
        None if selected.is_none() && users.is_empty() => {
            bail!("Unknown widget '{id}'. See `pleat widgets`.")
        }
        None if selected.is_none() => {
            let mut problems = report
                .errors
                .iter()
                .filter(|e| e.missing_definition() == Some(id))
                .peekable();
            if problems.peek().is_none() {
                terminal::print_error(&format!("Missing definition '{id}'. See `pleat widgets`."));
            }
            for problem in problems {
                terminal::print_error(&terminal::diagnostic(problem));
            }
            failed = true;
        }
        None => {}
    }
    if !users.is_empty() {
        println!("\nUsed by");
        for name in users {
            let label = report
                .instances
                .get(name)
                .and_then(|item| item.overrides.get("label"))
                .map(value)
                .unwrap_or_default();
            println!("  {name:<14} {label:<16} {}", roles(&report, name, id));
        }
    }
    for problem in problems {
        terminal::print_error(&problem);
        failed = true;
    }
    Ok(ExitCode::from(failed as u8))
}

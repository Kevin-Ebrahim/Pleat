use crate::terminal::{self, constraints, heading, path, printable, value};
use anyhow::Result;
use pleat::{Definition, DefinitionInfo, Inspection, Listing, Origin, ReferenceKind, Site};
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
                println!("  {}", printable(&row));
            }
        }
    }
    for problem in &report.errors {
        terminal::print_error(&terminal::diagnostic(problem));
    }
}

fn site(at: &Site) -> String {
    format!("{}:{}", printable(&path(&at.file)), at.line)
}

pub(super) fn describe(id: &str, definition: &DefinitionInfo) {
    let DefinitionInfo {
        path: file,
        metadata,
        setting_definitions,
        kind,
        ..
    } = definition;
    let metadata = metadata.as_ref();
    let meta = |k: &str| metadata.and_then(|m| m.get(k)).map(value);
    let name = meta("name").unwrap_or_else(|| id.to_owned());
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
        printable(&path(file)),
        kind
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
        heading(&printable(&format!("Instance · {id}"))),
        printable(definition),
        roles(report, id, definition)
    );
    let Some(item) = report.details(id) else {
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
                Origin::Temporary => "temporary override".into(),
                Origin::Default => "default".into(),
                Origin::Reset(at) => format!("default (reset at {})", site(at)),
                Origin::Override(at) => site(at),
            };
            println!("  {key:<14} {:<12} {origin}", value(val));
        }
    }
}

pub fn show(
    id: &str,
    lookup: Result<pleat::Lookup>,
    layout: &Path,
    defaults: &Path,
) -> Result<ExitCode> {
    let detail = match lookup {
        Ok(detail) => detail,
        Err(error) => {
            super::distribution::details(layout, defaults, id, None)?;
            return Err(error);
        }
    };
    let report = &detail.inspection;
    if detail.builtin {
        println!("{}", heading(&format!("Built-in · {id}")));
        println!("Configure this element under {id}.");
    }
    if let Some(target) = &detail.instance {
        instance(report, id, target);
    }
    if let Some(definition) = &detail.definition {
        if detail.instance.is_some() {
            println!("\nDefinition · {id}");
        }
        describe(id, definition);
    }
    if let Some(warning) = &detail.warning {
        eprintln!(
            "Warning: '{id}' needs layout overrides. Definition defaults: {}",
            terminal::diagnostic(warning)
        );
    }
    let users = report.users_of(id);
    if !users.is_empty() {
        println!("\nUsed by");
        for name in users {
            let label = report
                .details(name)
                .and_then(|item| item.overrides.get("label"))
                .map(value)
                .unwrap_or_default();
            println!(
                "  {:<14} {label:<16} {}",
                printable(name),
                roles(report, name, id)
            );
        }
    }
    super::distribution::details(layout, defaults, id, detail.instance.as_deref())?;
    for problem in detail.errors() {
        terminal::print_error(&terminal::diagnostic(problem));
    }
    if let Some(error) = &detail.default_error {
        terminal::print_error(&format!(
            "Definition defaults: {}",
            terminal::diagnostic(error)
        ));
    }
    Ok(ExitCode::from(detail.failed() as u8))
}

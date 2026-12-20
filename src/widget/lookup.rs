use crate::terminal::{constraints, heading, path, value};
use anyhow::{Result, bail};
use pleat::{Definition, Entry, Inspection, Origin, Site};
use std::path::Path;

fn placements(report: &Inspection, id: &str) -> String {
    report
        .placements_of(id)
        .chain(report.incoming_shortcuts(id))
        .map(crate::terminal::reference)
        .collect::<Vec<_>>()
        .join(", ")
}

pub fn list(entries: &[Entry], report: &Inspection, defaults: &Path) {
    let mut groups = [Vec::new(), Vec::new(), Vec::new()];
    for row in entries {
        let id = &row.id;
        let places = placements(report, id);
        match &row.definition {
            Definition::Resolved {
                path: file,
                definition_id,
                ..
            } => {
                if !places.is_empty() {
                    groups[0].push(format!("{id:<20} {definition_id:<16} {places}"));
                } else {
                    let group = if file.starts_with(defaults.join("widgets")) {
                        2
                    } else {
                        1
                    };
                    let alias = if id == definition_id {
                        String::new()
                    } else {
                        format!(" uses {definition_id}")
                    };
                    groups[group].push(format!("{id}{alias}"));
                }
            }
            Definition::Invalid { error } => {
                groups[1].push(format!("{id}  {}", crate::terminal::diagnostic(error)))
            }
        }
    }
    for (label, rows) in ["In use", "Local definitions", "Bundled definitions"]
        .into_iter()
        .zip(groups)
    {
        if rows.is_empty() {
            continue;
        }
        println!("{}", heading(label));
        for row in rows {
            println!("  {row}")
        }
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

pub fn show(layout: &Path, defaults: &Path, profile: Option<&str>, id: &str) -> Result<()> {
    let (report, definition) = pleat::lookup(layout, defaults, profile, id)?;
    let problem = report
        .errors
        .iter()
        .find(|e| matches!(&e.failure, pleat::Failure::Provider(name) if name == id));
    let instance = report.instances.get(id);
    if let Some(item) = instance {
        println!(
            "{}\nDefinition   {}",
            heading(&format!("Instance · {id}")),
            item.definition
        );
        let place = placements(&report, id);
        println!(
            "Placement    {}",
            if place.is_empty() { "unplaced" } else { &place }
        );
        if !item.overrides.is_empty() {
            println!("\nOverrides");
            for (key, val) in &item.overrides {
                println!("  {key:<14} {}", value(val))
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
    if let Some(definition) = definition {
        if let Definition::Invalid { error } = &definition {
            let message = crate::terminal::diagnostic(error);
            if instance.is_some_and(|i| i.definition == id) {
                eprintln!("Warning: '{id}' needs layout overrides. Definition defaults: {message}");
            } else {
                bail!("{message}");
            }
        } else {
            if instance.is_some() {
                println!("\nDefinition · {id}")
            }
            describe(&definition);
        }
        let mut used = report
            .instances
            .iter()
            .filter(|(_, i)| i.definition == id)
            .peekable();
        if used.peek().is_some() {
            println!("\nUsed by");
            for (name, item) in used {
                let label = item.overrides.get("label").map(value).unwrap_or_default();
                println!("  {name:<14} {label:<16} {}", placements(&report, name));
            }
        }
    } else if instance.is_none() && problem.is_none() {
        bail!("Unknown widget '{id}'. See `pleat widgets`.")
    }
    if let Some(error) = problem {
        bail!("{}", crate::terminal::diagnostic(error))
    }
    Ok(())
}

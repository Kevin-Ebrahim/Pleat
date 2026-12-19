use std::{
    env,
    io::{self, IsTerminal},
    path::Path,
};

pub fn path(path: &Path) -> String {
    if let Some(home) = env::home_dir()
        && let Ok(rest) = path.strip_prefix(home)
    {
        return Path::new("~").join(rest).display().to_string();
    }
    path.display().to_string()
}

pub fn heading(message: &str) -> String {
    if io::stdout().is_terminal() && env::var_os("NO_COLOR").is_none() {
        format!("\x1b[1m{message}\x1b[0m")
    } else {
        message.to_owned()
    }
}

pub fn error(message: &str) {
    let label = if io::stderr().is_terminal() && env::var_os("NO_COLOR").is_none() {
        "\x1b[31mpleat:\x1b[0m"
    } else {
        "pleat:"
    };
    eprintln!("{label} {message}");
}

pub fn value(v: &serde_json::Value) -> String {
    v.as_str()
        .map(|s| s.escape_debug().to_string())
        .unwrap_or_else(|| v.to_string())
}

pub fn constraints(spec: &serde_json::Value) -> String {
    let mut desc = spec["type"].as_str().unwrap_or("value").to_owned();
    match (spec.get("min"), spec.get("max")) {
        (Some(a), Some(b)) => desc.push_str(&format!(" from {a} to {b}")),
        (Some(a), _) => desc.push_str(&format!(" at least {a}")),
        (_, Some(b)) => desc.push_str(&format!(" at most {b}")),
        _ => {}
    }
    if let Some(step) = spec.get("step") {
        desc.push_str(&format!(", step {step}"))
    }
    if let Some(options) = spec["options"].as_object() {
        desc.push_str(&format!(
            " [{}]",
            options
                .iter()
                .map(|(k, v)| format!("{k} ({})", value(v)))
                .collect::<Vec<_>>()
                .join(", ")
        ));
    }
    desc
}

pub fn check(layout: &Path, report: &pleat::Inspection, origin: &str) {
    println!("{}", heading("Layout valid"));
    println!("Config       {}", path(layout));
    println!(
        "Profile      {} ({origin})",
        report.profile.as_deref().unwrap_or("base")
    );
    let count = |n, singular, plural| format!("{n} {}", if n == 1 { singular } else { plural });
    println!(
        "Layout       {}, {}, {}",
        count(report.islands, "island", "islands"),
        count(report.buttons, "bar widget", "bar widgets"),
        count(report.activities, "activity", "activities")
    );
    let mut groups = std::collections::BTreeMap::new();
    let mut seen = std::collections::BTreeSet::new();
    for r in &report.references {
        if !r.active || !seen.insert(&r.instance) {
            continue;
        }
        if let Some(instance) = report.instances.get(&r.instance) {
            groups
                .entry(&instance.definition)
                .or_insert_with(Vec::new)
                .push((&r.instance, instance));
        }
    }
    for (id, instances) in groups {
        if instances.len() < 2 {
            continue;
        }
        println!("\n{}", heading(id));
        for (name, instance) in instances {
            let settings = instance
                .settings
                .iter()
                .map(|(k, v)| format!("{k} {}", value(v)))
                .collect::<Vec<_>>()
                .join(", ");
            println!("  {name:<12} {:<20} {settings}", report.placements(name));
        }
    }
}
pub fn quote(file: &Path) -> String {
    let s = file.to_string_lossy();
    if s.bytes()
        .all(|b| b.is_ascii_alphanumeric() || b"./_-".contains(&b))
    {
        return s.into_owned();
    }
    format!("'{}'", s.replace('\'', "'\"'\"'"))
}

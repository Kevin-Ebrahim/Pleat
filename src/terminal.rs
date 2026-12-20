mod runtime;
pub use runtime::{reload, started, status};
use std::{
    env,
    io::{self, IsTerminal},
    path::Path,
};

fn home() -> Option<std::path::PathBuf> {
    env::home_dir().filter(|p| p.is_absolute() && p.parent().is_some())
}

fn under_home(path: &Path) -> Option<&Path> {
    path.strip_prefix(home()?).ok()
}

pub fn path(path: &Path) -> String {
    if let Some(rest) = under_home(path) {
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

// Some older validators and YAML errors still start with a plain filename.
// Only abbreviate the leading path. The rest can include literal user input.
pub(crate) fn leading_path(mut message: String) -> String {
    if let Some(home) = home()
        && let Some(rest) = message.strip_prefix(home.to_string_lossy().trim_end_matches('/'))
        && rest.starts_with('/')
    {
        message.replace_range(..message.len() - rest.len(), "~");
    }
    message
}

// Escape control characters without quoting already formatted paths or values.
pub fn printable(text: &str) -> String {
    let mut result = String::with_capacity(text.len());
    for ch in text.chars() {
        if ch.is_control() {
            result.extend(ch.escape_debug());
        } else {
            result.push(ch);
        }
    }
    result
}

pub fn diagnostic(problem: &pleat::LayoutError) -> String {
    printable(&problem.render(path, leading_path))
}

pub fn error(error: &anyhow::Error) {
    print_error(&printable(&pleat::render_error(error, path, leading_path)));
}

pub fn print_error(message: &str) {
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
                .map(|(k, v)| format!("{} ({})", k.escape_debug(), value(v)))
                .collect::<Vec<_>>()
                .join(", ")
        ));
    }
    desc
}

fn declaration(setting: &pleat::RejectedSetting) -> Option<String> {
    let spec = setting.spec.as_ref()?;
    ["min", "max", "step", "options"]
        .iter()
        .any(|key| spec.get(key).is_some())
        .then(|| format!("  Declared as {}.", constraints(spec)))
}

pub fn reference(r: &pleat::Reference) -> String {
    use pleat::ReferenceKind::*;
    match &r.kind {
        Button { position, .. } => format!("{position} island"),
        Activity { side: None, .. } => "dynamic island".into(),
        Activity {
            side: Some(side), ..
        } => format!("{side} of clock"),
        Feedback => "feedback".into(),
        Override => "saved overrides".into(),
        Asset { path } => format!("uses {}/{}", r.definition, path.display()),
        DefinitionUse => format!("uses {}", r.definition),
        Popup { from, gesture } => printable(&format!("{from}.{gesture} opens popup")),
    }
}

fn context(layout: &Path, profile: &str, origin: &str) -> String {
    format!(
        "Config       {}\nProfile      {profile} ({origin})",
        path(layout)
    )
}

pub fn diagnostics(layout: &Path, defaults: &Path, report: &pleat::Inspection, origin: &str) {
    if !report.errors.is_empty()
        && let Some(profile) = &report.profile
    {
        eprintln!("{}", context(layout, profile, origin));
    }
    let mut missing = std::collections::BTreeMap::new();
    let mut blocked = false;
    for problem in &report.errors {
        if let Some(id) = problem.missing_definition() {
            let hints = missing
                .entry(id)
                .or_insert_with(std::collections::BTreeSet::new);
            hints.extend(problem.suggestion().cloned());
            continue;
        }
        blocked = true;
        print_error(&diagnostic(problem));
        if let Some(detail) = problem.rejected_setting().and_then(declaration) {
            eprintln!("{detail}");
        }
    }
    for (alias, hint) in report.missing_unplaced(layout, defaults) {
        if let Some(hints) = missing.get_mut(alias.definition.as_str()) {
            hints.extend(hint.map(pleat::WidgetSuggestion::Definition));
            continue;
        }
        let hint = hint
            .map(|name| format!(" Did you mean '{name}'?"))
            .unwrap_or_default();
        let subject = match &alias.kind {
            pleat::ReferenceKind::Popup { from, gesture } => {
                format!("Saved shortcut {from}.{gesture}")
            }
            _ => format!("Unplaced widget '{}'", alias.instance),
        };
        eprintln!(
            "Warning: {}:{}  {} uses missing definition '{}'.{hint} See `pleat widgets`.",
            printable(&path(&alias.site.file)),
            alias.site.line,
            printable(&subject),
            printable(&alias.definition)
        );
    }

    if missing.is_empty() {
        return;
    }
    for (id, hints) in missing {
        eprintln!("Missing definition '{id}'");
        for r in report.references_to(id) {
            eprintln!(
                "  {}:{}  {}  {}",
                path(&r.site.file),
                r.site.line,
                printable(&r.instance),
                reference(r)
            );
        }
        for hint in hints {
            match hint {
                pleat::WidgetSuggestion::Instance(name) => {
                    eprintln!("  Instance '{id}': Did you mean '{name}'?")
                }
                pleat::WidgetSuggestion::Definition(name) => {
                    eprintln!("  Definition in `use`: Did you mean '{name}'?")
                }
            }
        }
    }
    eprintln!("See `pleat widgets` for available widgets.");
    if blocked {
        eprintln!("Fix the other layout errors before installing missing packages.");
    } else {
        eprintln!(
            "Install each missing package with `pleat widget install <folder-or-https-url> --config {}`",
            quote(layout)
        );
    }
}

pub fn check(layout: &Path, report: &pleat::Inspection, origin: &str) {
    println!("{}", heading("Layout valid"));
    println!(
        "{}",
        context(layout, report.profile.as_deref().unwrap_or("base"), origin)
    );
    let count = |n, singular, plural| format!("{n} {}", if n == 1 { singular } else { plural });
    println!(
        "Layout       {}, {}, {}",
        count(report.islands, "island", "islands"),
        count(report.buttons, "bar widget", "bar widgets"),
        count(report.activities, "activity", "activities")
    );
    let mut groups = std::collections::BTreeMap::new();
    for (id, instance) in report.active_instances() {
        groups
            .entry(&instance.definition)
            .or_insert_with(Vec::new)
            .push((id, instance));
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
            let places = report
                .placements_of(name)
                .chain(report.incoming_shortcuts(name))
                .map(reference)
                .collect::<Vec<_>>()
                .join(", ");
            println!("  {name:<12} {places:<20} {settings}");
        }
    }
}
pub fn quote(file: &Path) -> String {
    // Keep the tilde outside quotes so the shell can expand it.
    match under_home(file) {
        Some(rest) => format!("~/{}", shell_word(rest)),
        None => shell_word(file),
    }
}

fn shell_word(file: &Path) -> String {
    let s = file.to_string_lossy();
    if s.bytes()
        .all(|b| b.is_ascii_alphanumeric() || b"./_-".contains(&b))
    {
        return s.into_owned();
    }
    format!("'{}'", s.replace('\'', "'\"'\"'"))
}

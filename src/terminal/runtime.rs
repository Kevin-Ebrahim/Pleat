use super::{constraints, declaration, path, print_error, value};
use crate::launcher::runtime::{Change, ReloadOutcome, StartOutcome, Summary};

pub fn started(outcome: &StartOutcome) {
    let (action, state) = match outcome {
        StartOutcome::Started(state) => ("Started Pleat", state),
        StartOutcome::AlreadyRunning(state) => ("Pleat is already running", state),
    };
    println!(
        "{action} on {} with profile {}. Revision {} ({})",
        state.screen,
        state.profile,
        state.revision,
        path(&state.path)
    );
}

pub fn status(summary: &Summary) {
    println!("Config       {}", path(&summary.path));
    println!("Profile      {}", summary.profile);
    println!("Display      {}", summary.screen);
    println!("Revision     {}", summary.revision);
    println!("Widgets      {} (active providers)", summary.count);
    if !summary.error.is_empty() {
        println!("Last error   {}", summary.error);
    }
}

pub fn reload(outcome: &ReloadOutcome) {
    match outcome {
        ReloadOutcome::Unchanged { revision } => {
            println!("Already up to date. Running revision {revision}.")
        }
        ReloadOutcome::Applied { revision, details } => {
            println!("Reloaded revision {revision}");
            for change in details {
                match change {
                    Change::Added { id } => println!("  Added {id}"),
                    Change::Removed { id } => println!("  Removed {id}"),
                    Change::Updated { id, settings } => {
                        println!("  Updated {id}");
                        for field in settings {
                            let show = |v: &Option<serde_json::Value>| {
                                v.as_ref().map(value).unwrap_or_else(|| "unset".into())
                            };
                            println!(
                                "    {id}.{}    {} → {}",
                                field.key,
                                show(&field.before),
                                show(&field.after)
                            );
                        }
                    }
                }
            }
        }
        ReloadOutcome::Rejected {
            revision,
            path: layout,
            profile,
            error,
            details,
        } => {
            let mut reason = error.clone();
            let mut kept = format!("profile {profile}");
            if let Some(details) = details {
                let setting = &details.setting;
                let name = format!("{}.{}", setting.instance, setting.key);
                reason = format!(
                    "{}:{}  {name} received {} ({}).",
                    path(&setting.site.file),
                    setting.site.line,
                    setting.received,
                    setting.reason
                );
                if let Some(detail) = declaration(setting) {
                    reason.push('\n');
                    reason.push_str(&detail);
                } else if let Some(spec) = &details.accepted_spec {
                    reason.push_str(&format!(
                        "\n  Last accepted declaration was {}.",
                        constraints(spec)
                    ));
                }
                if let Some(previous) = &details.accepted {
                    kept = format!("{name} set to {previous}")
                }
            }
            print_error(&format!(
                "Could not reload {}\n{reason}\n\nStill running revision {revision} with {kept}.",
                path(layout)
            ));
        }
    }
}

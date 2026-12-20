use super::{compose::local_path, document::Document};
use crate::{section, widgets::valid_widget_id};
use anyhow::{Context, Result, ensure};
use std::{fs, path::PathBuf};

pub(super) struct Selection {
    pub name: String,
    pub file: Option<PathBuf>,
}

// Only the entry file chooses a profile. Imported files and the selected
// profile are ordinary fragments, so neither can change that decision.
pub(super) fn select(doc: &mut Document, requested: Option<&str>) -> Result<Option<Selection>> {
    if !doc.value().contains_key("profiles")
        && !doc.value().contains_key("machines")
        && requested.is_none()
    {
        return Ok(None);
    }
    let root = doc.root();
    let profiles = section(doc.value(), "profiles", "profiles")
        .with_context(|| root.child("profiles").to_string())?;
    let machines = section(doc.value(), "machines", "machines")
        .with_context(|| root.child("machines").to_string())?;
    for (name, value) in profiles {
        let at = root.child("profiles").child(name);
        ensure!(
            valid_widget_id(name) && name != "base",
            "{at}: invalid profile name '{name}' (base is reserved)"
        );
        ensure!(
            local_path(value).is_some(),
            "{at}: profile '{name}' needs a local file path"
        );
    }
    let declared = || profiles.keys().map(String::as_str);
    for (host, value) in machines {
        let at = root.child("machines").child(host);
        ensure!(
            !host.trim().is_empty() && host.trim() == host,
            "{at}: expected a hostname"
        );
        ensure!(
            value.as_str().is_some_and(|s| profiles.contains_key(s)),
            "{at}: machine '{host}' needs a declared profile, got {value}.{}",
            hint(value.as_str().unwrap_or_default(), declared())
        );
    }
    let hostname;
    let name = if let Some(name) = requested {
        name
    } else if !machines.is_empty() {
        hostname = fs::read_to_string("/proc/sys/kernel/hostname")
            .context("cannot read hostname for machines")?;
        machines
            .get(hostname.trim())
            .and_then(|v| v.as_str())
            .unwrap_or("base")
    } else {
        "base"
    };
    let file = if name == "base" {
        None
    } else {
        let path = profiles.get(name).and_then(local_path).with_context(|| {
            format!(
                "{}: unknown profile '{name}'.{}",
                root.file.display(),
                hint(name, std::iter::once("base").chain(declared()))
            )
        })?;
        Some(root.file.with_file_name(path))
    };
    let selection = Selection {
        name: name.into(),
        file,
    };
    for key in ["profiles", "machines"] {
        doc.take(key);
    }
    Ok(Some(selection))
}

fn hint<'a>(name: &str, candidates: impl Iterator<Item = &'a str>) -> String {
    let names = candidates.collect::<Vec<_>>();
    if names.is_empty() {
        return String::new();
    }
    format!(
        "{} Available profiles: {}.",
        super::suggestion(name, names.iter().copied()),
        names.join(", ")
    )
}

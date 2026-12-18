use crate::{Files, Object, assets, config::Location, xdg};
use anyhow::{Context, Result, ensure};
use std::{
    env, fs,
    path::{Path, PathBuf},
};

fn image(path: &Path, files: &mut Files, out: &mut Vec<String>) {
    out.extend(assets::versioned_url(path, files));
}

fn desktop_entry(dir: &Path, name: &str, files: &mut Files) -> Option<PathBuf> {
    let entry = dir.join(format!("{name}.desktop"));
    files.insert(entry.clone());
    if entry.is_file() {
        return Some(entry);
    }
    for (dash, _) in name.match_indices('-') {
        let prefix = &name[..dash];
        if matches!(prefix, "" | "." | "..") {
            continue;
        }
        let sub = dir.join(prefix);
        if sub.is_dir()
            && let Some(found) = desktop_entry(&sub, &name[dash + 1..], files)
        {
            return Some(found);
        }
    }
    None
}

fn desktop_icon(name: &str, home: &Path, files: &mut Files) -> Option<String> {
    let dirs = env::var_os("XDG_DATA_DIRS")
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "/usr/local/share:/usr/share".into());
    let entry = std::iter::once(home.to_owned())
        .chain(env::split_paths(&dirs))
        .filter(|d| d.is_absolute())
        .find_map(|d| desktop_entry(&d.join("applications"), name, files))?;
    let data = fs::read_to_string(entry).ok()?;
    let mut main = false;
    let mut icon = None;
    for line in data.lines().map(str::trim) {
        if line.starts_with('[') {
            main = line == "[Desktop Entry]";
        } else if main
            && let Some((key, value)) = line.split_once('=')
            && key.trim().eq_ignore_ascii_case("icon")
        {
            icon = Some(value.trim());
        }
    }
    let mut chars = icon?.chars();
    let mut result = String::new();
    while let Some(c) = chars.next() {
        if c != '\\' {
            result.push(c);
            continue;
        }
        let decoded = match chars.next() {
            Some('s') => ' ',
            Some('n') => '\n',
            Some('t') => '\t',
            Some('r') => '\r',
            Some('\\') => '\\',
            Some(other) => {
                result.push('\\');
                other
            }
            None => '\\',
        };
        result.push(decoded);
    }
    Some(result)
}

fn app_name(name: &str) -> bool {
    name.chars()
        .enumerate()
        .all(|(i, c)| c.is_alphanumeric() || c == '_' || i > 0 && ".+-".contains(c))
        && !name.is_empty()
}

fn sources(
    value: &str,
    origin: &Path,
    key: &str,
    files: &mut Files,
    out: &mut Vec<String>,
) -> Result<()> {
    ensure!(
        !value.trim().is_empty() && !value.bytes().any(|b| b.is_ascii_control()),
        "{key} must be nonempty text"
    );
    if let Some(app) = value.strip_prefix("app:") {
        let name = app.strip_suffix(".desktop").unwrap_or(app);
        ensure!(
            app_name(name),
            "{key} needs an app name or desktop ID after app:"
        );
        let home = xdg("XDG_DATA_HOME", ".local/share");
        files.insert(xdg("XDG_STATE_HOME", ".local/state").join("omarchy/current/icons.revision"));
        let desktop = desktop_icon(name, &home, files);
        for icon in desktop.as_deref().into_iter().chain([name]) {
            if icon.contains('\0') {
                continue;
            }
            if icon.starts_with('/') {
                image(Path::new(icon), files, out);
            } else if app_name(icon) {
                image(
                    &home.join(format!("icons/hicolor/scalable/apps/{icon}.svg")),
                    files,
                    out,
                );
                out.push(format!("app:{icon}"));
            }
        }
    } else if !value.contains("://")
        && [".svg", ".png"]
            .iter()
            .any(|ext| value.to_ascii_lowercase().ends_with(ext))
    {
        let path = origin.with_file_name(value);
        image(&path.components().collect::<PathBuf>(), files, out);
    } else {
        ensure!(
            value.chars().count() == 1 || !value.contains(['/', ':']),
            "{key} needs a glyph, app:name or local SVG or PNG path"
        );
        out.push(value.to_owned());
    }
    Ok(())
}

pub fn resolve(
    name: &str,
    origins: [(&Object, Location<'_>); 2],
    files: &mut Files,
) -> Result<Object> {
    let mut icons = Object::new();
    for key in ["icon", "active_icon"] {
        let mut choices = Vec::new();
        let mut present = false;
        for (obj, lines) in origins {
            if let Some(v) = obj.get(key) {
                present = true;
                let value = v
                    .as_str()
                    .with_context(|| format!("{name}.{key} must be text"))?;
                let at = lines.child(key);
                sources(
                    value,
                    at.file,
                    &format!("{name}.{key}"),
                    files,
                    &mut choices,
                )
                .with_context(|| at.to_string())?;
            }
        }
        if present {
            let mut seen = std::collections::HashSet::new();
            choices.retain(|s| seen.insert(s.clone()));
            icons.insert(key.into(), choices.into());
        }
    }
    Ok(icons)
}

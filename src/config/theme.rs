use super::Document;
use crate::{Files, Object, section, text, xdg};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{fs, path::PathBuf};

pub fn hex(v: &Value, alpha: bool) -> bool {
    v.as_str()
        .and_then(|s| s.strip_prefix('#'))
        .is_some_and(|s| {
            (s.len() == 6 || alpha && s.len() == 8) && s.bytes().all(|b| b.is_ascii_hexdigit())
        })
}

pub fn resolve(theme: &Document, files: &mut Files) -> Result<(Value, Option<PathBuf>)> {
    let options = theme.value();
    let lines = theme.root();
    let source = text(options, "source", "omarchy")?;
    let mut palette_file = None;
    let mut imported = Value::Null;
    if source == "omarchy" {
        let current = xdg("XDG_STATE_HOME", ".local/state").join("omarchy/current");
        // Omarchy replaces the entire theme directory before publishing its name.
        files.insert(current.join("theme.name"));
        let path = current.join("theme/colors.toml");
        files.insert(path.clone());
        if path.is_file() {
            palette_file = Some(path.clone());
            imported = toml::from_str(
                &fs::read_to_string(&path).with_context(|| path.display().to_string())?,
            )
            .with_context(|| path.display().to_string())?;
        }
    }
    let mut colors = Object::new();
    for (key, default, tokens) in [
        ("paper", "#161516", &["background"][..]),
        ("ink", "#cabcae", &["bright_foreground", "foreground"]),
        ("muted", "#b8a593", &["foreground"]),
        ("line", "#383537", &["selection", "color8"]),
        ("accent", "#89a4ff", &["accent", "bright_blue", "color4"]),
    ] {
        let color = if let Some(v) = options.get(key) {
            ensure!(
                hex(v, false),
                "{}: theme.{key} needs a #RRGGBB color",
                lines.child(key)
            );
            v.clone()
        } else {
            tokens
                .iter()
                .map(|k| &imported[*k])
                .find(|v| hex(v, false))
                .cloned()
                .unwrap_or_else(|| default.into())
        };
        colors.insert(key.into(), color);
    }
    let defaults = json!({"red":"#ef7777","orange":"#ffa66a","yellow":"#ffcd75","green":"#93ca8b",
        "cyan":"#73cec9","blue":"#89a4ff","magenta":"#d591dd"});
    let mut palette = defaults.clone();
    for (name, value) in palette.as_object_mut().unwrap() {
        if hex(&imported[name], true) {
            *value = imported[name].clone();
        }
    }
    let overrides = section(options, "palette", "theme.palette")?;
    for (name, color) in overrides {
        let at = lines.child("palette").child(name);
        ensure!(
            name.starts_with(|c: char| c.is_ascii_lowercase())
                && name
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"_-".contains(&b))
                && !colors.contains_key(name)
                && name != "transparent",
            "{at}: theme.palette: invalid or reserved name '{name}'"
        );
        ensure!(
            hex(color, true),
            "{at}: theme.palette.{name} needs a hex color"
        );
        palette[name] = color.clone();
    }
    // Monochrome Omarchy themes can map both warning hues to grey.
    for (name, hue) in [("battery_low", "yellow"), ("battery_critical", "red")] {
        if overrides.contains_key(name) {
            continue;
        }
        let color = palette[hue].as_str().unwrap();
        let rgb = color[color.len() - 6..].to_ascii_lowercase();
        let grey = rgb[..2] == rgb[2..4] && rgb[..2] == rgb[4..];
        palette[name] = if grey && !overrides.contains_key(hue) {
            defaults[hue].clone()
        } else {
            palette[hue].clone()
        };
    }
    palette.as_object_mut().unwrap().extend(colors.clone());
    palette["transparent"] = "#00000000".into();
    let font = text(options, "font", "system")
        .with_context(|| format!("{}: theme.font must name a font", lines.child("font")))?;
    colors.insert(
        "font".into(),
        if font == "system" { "monospace" } else { font }.into(),
    );
    colors.insert("palette".into(), palette);
    Ok((Value::Object(colors), palette_file))
}

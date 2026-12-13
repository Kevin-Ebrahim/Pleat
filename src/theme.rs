use crate::{Files, Object, fields, section, text, xdg};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::fs;

pub fn hex(v: &Value, alpha: bool) -> bool {
    v.as_str()
        .and_then(|s| s.strip_prefix('#'))
        .is_some_and(|s| {
            (s.len() == 6 || alpha && s.len() == 8) && s.bytes().all(|b| b.is_ascii_hexdigit())
        })
}

pub fn resolve(options: &Object, files: &mut Files) -> Result<Value> {
    fields(
        options,
        "theme",
        &[
            "source", "font", "icons", "palette", "paper", "ink", "muted", "line", "accent",
        ],
    )?;
    let source = text(options, "source", "omarchy")?;
    ensure!(
        matches!(source, "omarchy" | "custom"),
        "theme.source must be omarchy or custom"
    );
    ensure!(
        text(options, "icons", "system")? == "system",
        "theme.icons only supports system"
    );
    let mut imported = Value::Null;
    if source == "omarchy" {
        let path = xdg("XDG_STATE_HOME", ".local/state").join("omarchy/current/theme/colors.toml");
        files.insert(path.clone());
        if path.is_file() {
            imported = toml::from_str(&fs::read_to_string(&path)?)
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
            ensure!(hex(v, false), "theme.{key} needs a #RRGGBB color");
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
    let mut palette = json!({"red":"#ef7777","orange":"#ffa66a","yellow":"#ffcd75","green":"#93ca8b",
        "cyan":"#73cec9","blue":"#89a4ff","magenta":"#d591dd"});
    for (name, value) in palette.as_object_mut().unwrap() {
        if hex(&imported[name], true) {
            *value = imported[name].clone();
        }
    }
    for (name, color) in section(options, "palette", "theme.palette")? {
        ensure!(
            name.starts_with(|c: char| c.is_ascii_lowercase())
                && name
                    .bytes()
                    .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b"_-".contains(&b))
                && !colors.contains_key(name)
                && name != "transparent",
            "theme.palette: invalid or reserved name '{name}'"
        );
        ensure!(hex(color, true), "theme.palette.{name} needs a hex color");
        palette[name] = color.clone();
    }
    palette.as_object_mut().unwrap().extend(colors.clone());
    palette["transparent"] = "#00000000".into();
    let font = text(options, "font", "system").context("theme.font must name a font")?;
    colors.insert(
        "font".into(),
        if font == "system" { "monospace" } else { font }.into(),
    );
    colors.insert("palette".into(), palette);
    Ok(Value::Object(colors))
}

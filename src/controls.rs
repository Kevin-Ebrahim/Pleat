use crate::{Object, fields, mapping, section, styles::Scope, theme};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{env, os::unix::fs::PermissionsExt};

fn command<'a>(v: &'a Value, key: &str) -> Result<&'a Vec<Value>> {
    v.as_array()
        .filter(|args| {
            !args.is_empty()
                && args.iter().all(|arg| {
                    arg.as_str()
                        .is_some_and(|s| !s.is_empty() && !s.contains('\0'))
                })
        })
        .with_context(|| format!("{key} must be a list of command arguments"))
}

fn text_fields(obj: &Object, path: &str, keys: &[&str]) -> Result<()> {
    for k in keys {
        ensure!(
            obj.get(*k).is_none_or(Value::is_string),
            "{path}.{k} must be text"
        );
    }
    Ok(())
}

fn value_control(v: &Value, key: &str, allowed: &[&str]) -> Result<()> {
    let settings = mapping(v, key)?;
    fields(settings, key, allowed)?;
    text_fields(settings, key, &["field", "label"])?;
    ensure!(
        v["field"].as_str().is_some_and(|s| !s.trim().is_empty()),
        "{key} needs a field from the status response"
    );
    ensure!(
        v["field"] != "enabled",
        "{key}.field needs a distinct status field, enabled is reserved for the toggle"
    );
    let args = command(&v["set"], &format!("{key}.set"))?;
    ensure!(
        args[1..].iter().any(|s| s == "{value}"),
        "{key}.set needs a standalone {{value}} argument"
    );
    Ok(())
}

fn slider(v: &Value, key: &str) -> Result<()> {
    value_control(
        v,
        key,
        &[
            "field",
            "label",
            "unit",
            "min",
            "max",
            "step",
            "reverse_scroll",
            "set",
            "colors",
            "low_label",
            "high_label",
        ],
    )?;
    text_fields(mapping(v, key)?, key, &["unit", "low_label", "high_label"])?;
    let int = |n: &Value| n.as_i64().filter(|i| i.unsigned_abs() <= i32::MAX as u64);
    let range = (
        int(&v["min"]),
        int(&v["max"]),
        int(v.get("step").unwrap_or(&json!(1))),
    );
    ensure!(
        matches!(range,(Some(low),Some(high),Some(step)) if low<high && step>0 && (high-low)%step==0),
        "{key} needs integer min < max and a positive step that divides the range"
    );
    ensure!(
        v.get("reverse_scroll").is_none_or(Value::is_boolean),
        "{key}.reverse_scroll must be boolean"
    );
    if let Some(colors) = v.get("colors") {
        ensure!(
            colors
                .as_array()
                .is_some_and(|cs| cs.len() == 3 && cs.iter().all(|c| theme::hex(c, false))),
            "{key}.colors needs three #RRGGBB colors"
        );
    }
    Ok(())
}

fn has_profile_helper() -> bool {
    env::split_paths(&env::var_os("PATH").unwrap_or_default()).any(|dir| {
        dir.join("omarchy-powerprofiles-set")
            .metadata()
            .is_ok_and(|m| m.is_file() && m.permissions().mode() & 0o111 != 0)
    })
}

pub fn resolve(name: &str, w: &mut Object) -> Result<()> {
    text_fields(w, name, &["label", "icon", "active_icon", "fallback"])?;
    let source = w.entry("source").or_insert(json!("command")).clone();
    let audio = source == "audio";
    match source.as_str() {
        Some("command") => {
            if w.contains_key("selection") {
                w.entry("popup").or_insert(json!({}));
            }
            ensure!(
                w.get("icon").is_some_and(|v| v != "")
                    && (w.contains_key("action") || w.contains_key("popup")),
                "{name} needs an icon and an action or popup"
            );
            ensure!(
                w.get("interval")
                    .is_none_or(|n| matches!(n.as_u64(), Some(1..=86400))),
                "{name}: invalid interval"
            );
            for key in ["action", "status"] {
                if let Some(v) = w.get(key) {
                    command(v, &format!("{name}.{key}"))?;
                }
            }
        }
        Some("audio" | "network" | "battery") => {
            ensure!(
                !["action", "status", "interval"]
                    .iter()
                    .any(|key| w.contains_key(*key)),
                "{name}: only command widgets take commands"
            );
        }
        _ => anyhow::bail!("{name}: unknown source"),
    }
    if let Some(s) = w.get("slider") {
        ensure!(
            w.contains_key("status"),
            "{name}.slider needs a status command"
        );
        slider(s, &format!("{name}.slider"))?;
    }
    if let Some(s) = w.get("selection") {
        let key = format!("{name}.selection");
        ensure!(w.contains_key("status"), "{key} needs a status command");
        value_control(s, &key, &["field", "label", "options", "set"])?;
        let options = mapping(&s["options"], &format!("{key}.options"))?;
        ensure!(
            !options.is_empty()
                && options.iter().all(|(k, v)| !k.trim().is_empty()
                    && !k.contains('\0')
                    && v.as_str().is_some_and(|label| !label.trim().is_empty())),
            "{key}.options must map text values to labels"
        );
        ensure!(
            w.get("slider")
                .is_none_or(|slider| slider["field"] != s["field"]),
            "{key}.field needs a distinct status field"
        );
    }
    if source == "battery" {
        w.insert(
            "profile_command".into(),
            if has_profile_helper() {
                json!(["omarchy-powerprofiles-set", "autodetect"])
            } else {
                json!(["powerprofilesctl", "set"])
            },
        );
    }
    if audio || source == "battery" {
        w.entry("popup").or_insert(json!({}));
    }
    let popup = section(w, "popup", &format!("{name}.popup"))?;
    for key in popup.keys() {
        ensure!(
            key == "qml" || Scope::Popup.allows(key),
            "{name}.popup: unknown option '{key}'"
        );
    }
    if let Some(qml) = popup.get("qml") {
        ensure!(
            qml.as_str()
                .is_some_and(|s| !s.contains('\0') && s.ends_with(".qml")),
            "{name}.popup.qml must name a QML file"
        );
    }
    let action = audio || w.contains_key("action");
    let popup = w.contains_key("popup");
    let adjust = audio || w.contains_key("slider");
    let mut defaults = json!({});
    if action {
        defaults["left"] = "action".into();
    }
    if popup {
        defaults[if action && !audio { "right" } else { "left" }] = "popup".into();
    }
    if audio {
        defaults["right"] = "action".into();
    }
    if adjust {
        defaults["scroll"] = "adjust".into();
    }
    let bindings = section(w, "interactions", &format!("{name}.interactions"))?;
    fields(
        bindings,
        &format!("{name}.interactions"),
        &["left", "right", "middle", "scroll"],
    )?;
    for (gesture, binding) in bindings {
        let allowed = if gesture == "scroll" {
            binding == "adjust" && adjust
        } else {
            (binding == "popup" && popup) || (binding == "action" && action)
        };
        ensure!(
            binding == "none" || allowed,
            "{name}.interactions.{gesture}: unsupported binding {binding}"
        );
        defaults[gesture] = binding.clone();
    }
    w.insert("interactions".into(), defaults);
    Ok(())
}

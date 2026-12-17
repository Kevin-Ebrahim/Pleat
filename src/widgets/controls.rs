use crate::{
    Object,
    config::{Scope, hex},
    fields, mapping, section,
};
use anyhow::{Context, Result, ensure};
use rustix::fs::{Access, access};
use serde_json::{Value, json};
use std::env;

#[derive(serde::Serialize, Clone, Copy, PartialEq)]
#[serde(rename_all = "kebab-case")]
pub(super) enum Source {
    Command,
    Audio,
    Battery,
    Bluetooth,
    Brightness,
    Clock,
    Calendar,
    Timer,
    Stopwatch,
    WorldClock,
    Media,
    Network,
    NightLight,
    Notifications,
}

enum Control {
    Slider,
    Selection,
}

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

fn value_control(v: &Value, key: &str, role: Control) -> Result<()> {
    let allowed: &[&str] = match role {
        Control::Slider => &[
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
        Control::Selection => &["field", "label", "options", "set"],
    };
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
    value_control(v, key, Control::Slider)?;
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
                .is_some_and(|cs| cs.len() == 3 && cs.iter().all(|c| hex(c, false))),
            "{key}.colors needs three #RRGGBB colors"
        );
    }
    Ok(())
}

fn qml_file(settings: &Object, key: &str) -> Result<()> {
    if let Some(qml) = settings.get("qml") {
        ensure!(
            qml.as_str()
                .is_some_and(|s| !s.contains('\0') && s.ends_with(".qml")),
            "{key}.qml must name a QML file"
        );
    }
    Ok(())
}

fn activity(w: &Object, key: &str) -> Result<()> {
    let settings = section(w, "activity", key)?;
    fields(
        settings,
        key,
        &["field", "unit", "shortcut", "completion", "qml"],
    )?;
    for (name, value) in settings {
        ensure!(
            value
                .as_str()
                .is_some_and(|s| !s.trim().is_empty() && !s.contains(['\n', '\r'])),
            "{key}.{name} needs nonempty single-line text"
        );
    }
    if settings.contains_key("qml") {
        qml_file(settings, key)?;
        ensure!(
            !["status", "action", "interval"]
                .iter()
                .any(|k| w.contains_key(*k))
                && !["field", "unit", "completion"]
                    .iter()
                    .any(|k| settings.contains_key(*k)),
            "{key}.qml supplies its own state, actions and completions"
        );
    } else {
        ensure!(
            w.contains_key("status"),
            "{key} needs a status command or qml"
        );
        ensure!(
            !settings.contains_key("unit") || settings.contains_key("field"),
            "{key}.unit needs a field"
        );
        ensure!(
            !settings.contains_key("shortcut") || w.contains_key("action"),
            "{key}.shortcut needs an action"
        );
    }
    Ok(())
}

fn has_helper(name: &str) -> bool {
    env::split_paths(&env::var_os("PATH").unwrap_or_default()).any(|dir| {
        let helper = dir.join(name);
        helper.is_file() && access(&helper, Access::EXEC_OK).is_ok()
    })
}

pub(super) fn resolve(name: &str, w: &mut Object) -> Result<Source> {
    text_fields(w, name, &["label", "icon", "active_icon", "fallback"])?;
    let source = match w.shift_remove("source") {
        None => Source::Command,
        Some(s) => match s.as_str() {
            Some("command") => Source::Command,
            Some("audio") => Source::Audio,
            Some("battery") => Source::Battery,
            Some("bluetooth") => Source::Bluetooth,
            Some("brightness") => Source::Brightness,
            Some("clock") => Source::Clock,
            Some("calendar") => Source::Calendar,
            Some("timer") => Source::Timer,
            Some("stopwatch") => Source::Stopwatch,
            Some("world-clock") => Source::WorldClock,
            Some("media") => Source::Media,
            Some("network") => Source::Network,
            Some("night-light") => Source::NightLight,
            Some("notifications") => Source::Notifications,
            _ => anyhow::bail!("{name}: unknown source"),
        },
    };
    for key in ["format", "date_format"] {
        if let Some(value) = w.get(key) {
            ensure!(
                matches!(source, Source::Clock | Source::Calendar)
                    && value.as_str().is_some_and(|s| !s.trim().is_empty()),
                "{name}.{key} needs nonempty text on a clock or calendar"
            );
        }
    }
    if let Some(start) = w.get("week_start") {
        ensure!(
            source == Source::Calendar && matches!(start.as_str(), Some("monday" | "sunday")),
            "{name}.week_start needs monday or sunday on a calendar"
        );
    }
    if let Some(queue) = w.get("queue") {
        let path = format!("{name}.queue");
        ensure!(source == Source::Media, "{path} needs a media widget");
        let settings = mapping(queue, &path)?;
        fields(settings, &path, &["swipe_left", "swipe_right"])?;
        for (key, value) in settings {
            ensure!(
                matches!(
                    value.as_str(),
                    Some("remove" | "play_next" | "play_last" | "none")
                ),
                "{path}.{key} needs remove, play_next, play_last or none"
            );
        }
    }
    if let Some(cities) = w.get("cities") {
        let list = cities
            .as_array()
            .filter(|_| source == Source::WorldClock)
            .with_context(|| {
                format!("{name}.cities needs a list of time zone IDs on a world clock")
            })?;
        let zones = std::fs::read_to_string("/usr/share/zoneinfo/zone.tab")
            .with_context(|| format!("{name}.cities needs tzdata"))?;
        let mut available: std::collections::HashSet<_> = zones
            .lines()
            .filter(|line| !line.starts_with('#'))
            .filter_map(|line| line.split('\t').nth(2))
            .collect();
        for city in list {
            ensure!(
                city.as_str().is_some_and(|zone| available.remove(zone)),
                "{name}.cities: unknown or duplicate time zone {city}"
            );
        }
    }
    for key in ["display_device", "keyboard_device"] {
        if let Some(device) = w.get(key) {
            ensure!(
                source == Source::Brightness
                    && device.as_str().is_some_and(|s| !s.is_empty()
                        && s.bytes()
                            .all(|b| b.is_ascii_alphanumeric() || b"_.:-".contains(&b))),
                "{name}.{key} requires an exact brightness device name on a brightness widget"
            );
        }
    }
    if let Some(speed) = w.get("trackpad_speed") {
        crate::config::trackpad_speed(speed).with_context(|| name.to_owned())?;
    }
    if w.contains_key("activity") {
        ensure!(
            source == Source::Command,
            "{name}.activity needs a command widget"
        );
        activity(w, &format!("{name}.activity"))?;
        w.entry("popup").or_insert(json!({}));
    }
    let builtin_action = matches!(
        source,
        Source::Audio | Source::Clock | Source::Media | Source::Notifications
    );
    match source {
        Source::Command | Source::NightLight => {
            if source == Source::NightLight {
                ensure!(
                    w.contains_key("slider")
                        && w.contains_key("action")
                        && !w.contains_key("selection"),
                    "{name}: night-light needs a temperature slider and toggle action without a selection"
                );
            }
            if source == Source::NightLight || w.contains_key("selection") {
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
        Source::Clock
        | Source::Calendar
        | Source::Timer
        | Source::Stopwatch
        | Source::WorldClock
        | Source::Audio
        | Source::Media
        | Source::Notifications
        | Source::Network
        | Source::Battery
        | Source::Bluetooth
        | Source::Brightness => {
            ensure!(
                !["action", "status", "interval"]
                    .iter()
                    .any(|key| w.contains_key(*key)),
                "{name}: only command widgets take commands"
            );
        }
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
        value_control(s, &key, Control::Selection)?;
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
        // JavaScript enumerates integer-like keys numerically, regardless of YAML order.
        w["selection"]["order"] = json!(options.keys().collect::<Vec<_>>());
    }
    // Match world-zones' local row before the full city catalog arrives.
    if source == Source::WorldClock {
        let local = jiff::tz::TimeZone::system();
        w.insert("local_zone".into(), json!(local.iana_name()));
    }
    if source == Source::Battery {
        w.insert(
            "profile_command".into(),
            if has_helper("omarchy-powerprofiles-set") {
                json!(["omarchy-powerprofiles-set", "autodetect"])
            } else {
                json!(["powerprofilesctl", "set"])
            },
        );
    }
    if source == Source::Bluetooth && has_helper("omarchy-bluetooth-power") {
        w.insert("power_command".into(), json!(["omarchy-bluetooth-power"]));
    }
    if source == Source::Notifications {
        w.insert("omarchy_shell".into(), json!(has_helper("omarchy-shell")));
    }
    if source == Source::NightLight
        && w.get("status").and_then(|args| args.get(0)) == Some(&json!("omarchy"))
        && !has_helper("omarchy")
    {
        w.insert("missing_omarchy".into(), json!(true));
    }
    if builtin_action
        || matches!(
            source,
            Source::Battery
                | Source::Calendar
                | Source::Timer
                | Source::Stopwatch
                | Source::WorldClock
        )
    {
        w.entry("popup").or_insert(json!({}));
    }
    let popup = section(w, "popup", &format!("{name}.popup"))?;
    for key in popup.keys() {
        ensure!(
            key == "qml" || Scope::Popup.allows(key),
            "{name}.popup: unknown option '{key}'"
        );
    }
    qml_file(popup, &format!("{name}.popup"))?;
    let action = builtin_action || w.contains_key("action");
    let popup = w.contains_key("popup");
    let adjust = matches!(source, Source::Audio | Source::Brightness) || w.contains_key("slider");
    let mut defaults = json!({});
    if action {
        defaults["left"] = "action".into();
    }
    if popup {
        defaults[if action && !builtin_action {
            "right"
        } else {
            "left"
        }] = "popup".into();
    }
    if builtin_action {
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
            (binding == "popup" && popup)
                || (binding == "action" && action)
                || binding
                    .as_str()
                    .is_some_and(|s| s.starts_with("popup:") && s.len() > 6)
        };
        ensure!(
            binding == "none" || allowed,
            "{name}.interactions.{gesture}: unsupported binding {binding}"
        );
        defaults[gesture] = binding.clone();
    }
    w.insert("interactions".into(), defaults);
    Ok(source)
}

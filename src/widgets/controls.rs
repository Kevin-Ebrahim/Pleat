use crate::{
    Object,
    config::{Field, hex},
    mapping, section,
};
use anyhow::{Context, Result, ensure};
use rustix::fs::{Access, access};
use serde_json::{Value, json};
use std::env;

#[derive(serde::Serialize, Clone, Copy, PartialEq)]
#[serde(rename_all = "kebab-case")]
pub(super) enum Source {
    Command,
    AiUsage,
    Audio,
    Battery,
    Bluetooth,
    Brightness,
    Clock,
    Calendar,
    Timer,
    Stopwatch,
    Recording,
    Microphone,
    Camera,
    WorldClock,
    Weather,
    Media,
    Network,
    NightLight,
    Notifications,
    QuickAccess,
    Resources,
    Tray,
}

const SOURCES: &[(&str, Source)] = &[
    ("command", Source::Command),
    ("ai-usage", Source::AiUsage),
    ("audio", Source::Audio),
    ("battery", Source::Battery),
    ("bluetooth", Source::Bluetooth),
    ("brightness", Source::Brightness),
    ("clock", Source::Clock),
    ("calendar", Source::Calendar),
    ("timer", Source::Timer),
    ("stopwatch", Source::Stopwatch),
    ("recording", Source::Recording),
    ("microphone", Source::Microphone),
    ("camera", Source::Camera),
    ("world-clock", Source::WorldClock),
    ("weather", Source::Weather),
    ("media", Source::Media),
    ("network", Source::Network),
    ("night-light", Source::NightLight),
    ("notifications", Source::Notifications),
    ("quick-access", Source::QuickAccess),
    ("resources", Source::Resources),
    ("tray", Source::Tray),
];

pub(crate) fn sources() -> Vec<&'static str> {
    SOURCES.iter().map(|(name, _)| *name).collect()
}

fn value_control(v: &Value, key: &Field) -> Result<()> {
    ensure!(
        v["field"].as_str().is_some_and(|s| !s.trim().is_empty()),
        "{} needs a field from the status response",
        key.child("field")
    );
    ensure!(
        v["field"] != "enabled",
        "{} needs a distinct status field, enabled is reserved for the toggle",
        key.child("field")
    );
    let args = v["set"]
        .as_array()
        .with_context(|| format!("{} must be a list of command arguments", key.child("set")))?;
    ensure!(
        args.iter().skip(1).any(|s| s == "{value}"),
        "{} needs a standalone {{value}} argument",
        key.child("set")
    );
    Ok(())
}

fn slider(v: &Value, key: &Field) -> Result<()> {
    value_control(v, key)?;
    let bound = |name: &str| {
        v[name]
            .as_i64()
            .with_context(|| key.child(name).error("must be an integer"))
    };
    let (min, max) = (bound("min")?, bound("max")?);
    let step = v["step"].as_i64().unwrap_or(1);
    ensure!(
        min < max,
        key.child("min")
            .error("needs min < max")
            .related(key.child("max"))
    );
    ensure!(
        (max - min) % step == 0,
        key.child("step")
            .error("needs a positive step that divides the range")
            .related(key.child("min"))
            .related(key.child("max"))
    );
    if let Some(colors) = v.get("colors") {
        ensure!(
            colors
                .as_array()
                .is_some_and(|cs| cs.len() == 3 && cs.iter().all(|c| hex(c, false))),
            "{} needs three #RRGGBB colors",
            key.child("colors")
        );
    }
    Ok(())
}

fn qml_file(settings: &Object, key: &Field) -> Result<()> {
    if let Some(qml) = settings.get("qml") {
        ensure!(
            qml.as_str()
                .is_some_and(|s| !s.contains('\0') && s.ends_with(".qml")),
            "{} must name a QML file",
            key.child("qml")
        );
    }
    Ok(())
}

fn activity(w: &Object, key: &Field) -> Result<()> {
    let settings = section(w, "activity", &key.path)?;
    for (name, value) in settings {
        ensure!(
            value
                .as_str()
                .is_some_and(|s| !s.trim().is_empty() && !s.contains(['\n', '\r'])),
            "{} needs nonempty single-line text",
            key.child(name)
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
            "{} supplies its own state, actions and completions",
            key.child("qml")
        );
    } else {
        ensure!(
            w.contains_key("status"),
            "{key} needs a status command or qml"
        );
        ensure!(
            !settings.contains_key("unit") || settings.contains_key("field"),
            "{} needs a field",
            key.child("unit")
        );
        ensure!(
            !settings.contains_key("shortcut") || w.contains_key("action"),
            "{} needs an action",
            key.child("shortcut")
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

impl Source {
    pub(super) fn name(self) -> &'static str {
        SOURCES
            .iter()
            .find(|(_, source)| *source == self)
            .expect("registered widget source")
            .0
    }

    pub(super) fn from_definition(w: &Object) -> Option<Self> {
        match w.get("source") {
            None => Some(Self::Command),
            Some(value) => SOURCES
                .iter()
                .find(|(key, _)| value == *key)
                .map(|(_, source)| *source),
        }
    }
}

pub(super) fn resolve(name: &Field, w: &mut Object) -> Result<Source> {
    let source = Source::from_definition(w)
        .with_context(|| format!("{}: unknown source", name.child("source")))?;
    w.shift_remove("source");
    for key in ["format", "date_format"] {
        if let Some(value) = w.get(key) {
            ensure!(
                matches!(source, Source::Clock | Source::Calendar)
                    && value.as_str().is_some_and(|s| !s.trim().is_empty()),
                "{} needs nonempty text on a clock or calendar",
                name.child(key)
            );
        }
    }
    if w.contains_key("week_start") {
        ensure!(
            source == Source::Calendar,
            "{} needs monday or sunday on a calendar",
            name.child("week_start")
        );
    }
    if w.contains_key("queue") {
        let path = name.child("queue");
        ensure!(source == Source::Media, "{path} needs a media widget");
    }
    if w.contains_key("location") {
        ensure!(
            source == Source::Weather,
            "{} needs a weather widget",
            name.child("location")
        );
    }
    if let Some(cities) = w.get("cities") {
        let list = cities
            .as_array()
            .filter(|_| source == Source::WorldClock)
            .with_context(|| {
                format!(
                    "{} needs a list of time zone IDs on a world clock",
                    name.child("cities")
                )
            })?;
        let zones = std::fs::read_to_string("/usr/share/zoneinfo/zone.tab")
            .with_context(|| format!("{} needs tzdata", name.child("cities")))?;
        let mut available: std::collections::HashSet<_> = zones
            .lines()
            .filter(|line| !line.starts_with('#'))
            .filter_map(|line| line.split('\t').nth(2))
            .collect();
        for city in list {
            ensure!(
                city.as_str().is_some_and(|zone| available.remove(zone)),
                "{}: unknown or duplicate time zone {city}",
                name.child("cities")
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
                "{} requires an exact brightness device name on a brightness widget",
                name.child(key)
            );
        }
    }
    if w.contains_key("activity") {
        ensure!(
            source == Source::Command,
            "{} needs a command widget",
            name.child("activity")
        );
        activity(w, &name.child("activity"))?;
        w.entry("popup").or_insert(json!({}));
    }
    if source == Source::Resources {
        w.entry("metrics").or_insert(json!(["cpu", "ram", "gpu"]));
        if !w.contains_key("monitor") {
            let command = if env::var_os("OMARCHY_PATH").is_some_and(|p| !p.is_empty())
                && has_helper("omarchy-launch-tui")
            {
                json!(["omarchy-launch-tui", "btop"])
            } else {
                json!(["xdg-terminal-exec", "--", "btop"])
            };
            w.insert(
                "monitor_missing".into(),
                json!(!has_helper("btop") || !has_helper(command[0].as_str().unwrap())),
            );
            w.insert("monitor".into(), command);
        }
    } else {
        for key in ["metrics", "monitor"] {
            ensure!(
                !w.contains_key(key),
                "{} needs a resources widget",
                name.child(key)
            );
        }
    }
    let builtin_action = matches!(
        source,
        Source::Audio
            | Source::Clock
            | Source::Media
            | Source::Notifications
            | Source::QuickAccess
            | Source::Resources
    );
    match source {
        Source::Command | Source::NightLight => {
            if source == Source::NightLight {
                ensure!(
                    w.contains_key("slider")
                        && w.contains_key("action")
                        && !w.contains_key("selection"),
                    "{}: night-light needs a temperature slider and toggle action without a selection",
                    name.child(if w.contains_key("selection") {
                        "selection"
                    } else {
                        "source"
                    })
                );
            }
            if source == Source::NightLight || w.contains_key("selection") {
                w.entry("popup").or_insert(json!({}));
            }
            let has_icon = w.get("icon").is_some_and(|v| v != "");
            ensure!(
                has_icon && (w.contains_key("action") || w.contains_key("popup")),
                name.child(if has_icon { "action" } else { "icon" })
                    .error("needs an icon and an action or popup")
            );
        }
        Source::Clock
        | Source::Calendar
        | Source::Timer
        | Source::Stopwatch
        | Source::Recording
        | Source::Microphone
        | Source::Camera
        | Source::WorldClock
        | Source::Weather
        | Source::AiUsage
        | Source::Audio
        | Source::Media
        | Source::Notifications
        | Source::QuickAccess
        | Source::Resources
        | Source::Tray
        | Source::Network
        | Source::Battery
        | Source::Bluetooth
        | Source::Brightness => {
            for key in ["action", "status", "interval"] {
                ensure!(
                    !w.contains_key(key),
                    "{}: only command widgets take commands",
                    name.child(key)
                );
            }
        }
    }
    if let Some(s) = w.get("slider") {
        ensure!(
            w.contains_key("status"),
            "{} needs a status command",
            name.child("slider")
        );
        slider(s, &name.child("slider"))?;
    }
    if let Some(s) = w.get("selection") {
        let key = name.child("selection");
        ensure!(w.contains_key("status"), "{key} needs a status command");
        value_control(s, &key)?;
        let options = mapping(&s["options"], &key.child("options").to_string())?;
        ensure!(
            !options.is_empty()
                && options.iter().all(|(k, v)| !k.trim().is_empty()
                    && !k.contains('\0')
                    && v.as_str().is_some_and(|label| !label.trim().is_empty())),
            "{} must map text values to labels",
            key.child("options")
        );
        ensure!(
            w.get("slider")
                .is_none_or(|slider| slider["field"] != s["field"]),
            "{} needs a distinct status field",
            key.child("field")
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
                | Source::Recording
                | Source::Microphone
                | Source::Camera
                | Source::WorldClock
                | Source::Weather
                | Source::AiUsage
                | Source::Tray
        )
    {
        w.entry("popup").or_insert(json!({}));
    }
    let panel = name.child("popup");
    let popup = section(w, "popup", &panel.path)?;
    qml_file(popup, &panel)?;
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
    let interactions = name.child("interactions");
    let bindings = section(w, "interactions", &interactions.path)?;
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
            interactions
                .child(gesture)
                .error(format!("unsupported binding {binding}"))
        );
        defaults[gesture] = binding.clone();
    }
    w.insert("interactions".into(), defaults);
    Ok(source)
}

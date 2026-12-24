use serde_json::{Value, json};
use std::{
    fs,
    os::unix::fs::symlink,
    path::{Path, PathBuf},
    process::Command,
};
use tempfile::TempDir;

struct Fixture {
    root: TempDir,
    isolated_path: bool,
}

impl Fixture {
    fn new() -> Self {
        let root = tempfile::tempdir().unwrap();
        fs::create_dir(root.path().join("widgets")).unwrap();
        Self {
            root,
            isolated_path: false,
        }
    }

    fn path(&self, name: &str) -> PathBuf {
        self.root.path().join(name)
    }

    fn write(&self, name: &str, contents: &str) -> PathBuf {
        let path = self.path(name);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, contents).unwrap();
        path
    }

    fn run(&self, action: &str) -> Value {
        self.with_profile(action, None)
    }

    fn with_profile(&self, action: &str, profile: Option<&str>) -> Value {
        self.json(&[action], profile)
    }

    fn json(&self, args: &[&str], profile: Option<&str>) -> Value {
        let mut cmd = Command::new(env!("CARGO_BIN_EXE_pleat"));
        cmd.env_remove("PLEAT_PROFILE");
        if let Some(name) = profile {
            cmd.args(["--profile", name]);
        }
        cmd.env("XDG_STATE_HOME", self.root.path())
            .env("XDG_DATA_HOME", self.root.path())
            .env("XDG_DATA_DIRS", self.path("system"))
            .env("XDG_CONFIG_HOME", self.root.path());
        if self.isolated_path {
            cmd.env("PATH", self.root.path());
        }
        let path = self.path("pleat.yaml");
        if path.exists() {
            cmd.arg("--config").arg(path);
        }
        let output = cmd.args(args).arg("--json").output().unwrap();
        let data: Value =
            serde_json::from_slice(&output.stdout).unwrap_or_else(|e| panic!("{e}: {output:?}"));
        let failed = data.get("error").is_some()
            || data
                .as_array()
                .is_some_and(|rows| rows.iter().any(|row| row.get("error").is_some()));
        assert_eq!(output.status.code(), Some(i32::from(failed)), "{data}");
        data
    }

    fn check_errors(&self) -> String {
        let output = Command::new(env!("CARGO_BIN_EXE_pleat"))
            .env_remove("PLEAT_PROFILE")
            .args(["check", "--config"])
            .arg(self.path("pleat.yaml"))
            .output()
            .unwrap();
        assert_eq!(output.status.code(), Some(1), "{output:?}");
        assert!(output.stdout.is_empty());
        String::from_utf8(output.stderr).unwrap()
    }

    fn snapshot(&self, yaml: &str) -> Value {
        self.write("pleat.yaml", yaml);
        self.run("check")
    }

    fn load(&self, yaml: &str) -> Value {
        let mut result = self.snapshot(yaml);
        assert!(result.get("error").is_none(), "{result}");
        result["config"].take()
    }

    fn invalid(&self, yaml: &str, message: &str) -> Value {
        let result = self.snapshot(yaml);
        assert!(result.get("config").is_none(), "{yaml}: {result}");
        assert!(
            result["error"]
                .as_str()
                .is_some_and(|s| s.contains(message)),
            "expected {message} for {yaml}: {result}"
        );
        result
    }
}

fn watched(result: &Value, path: &Path) {
    assert!(
        result["watch"].as_array().unwrap().contains(&json!(path)),
        "{}: {result}",
        path.display()
    );
}

#[test]
fn shipped_layout_works_without_omarchy() {
    let mut f = Fixture::new();
    f.isolated_path = true;
    let result = f.run("check");
    let config = &result["config"];
    assert_eq!(config["theme"]["font"], "monospace");
    let widgets = config["widgets"].as_array().unwrap();
    for widget in widgets {
        assert!(widget["popup"].get("duration").is_none(), "{widget}");
    }
    assert_eq!(
        widgets
            .iter()
            .map(|w| w["id"].as_str().unwrap())
            .collect::<Vec<_>>(),
        [
            "resources",
            "media",
            "notifications",
            "brightness",
            "bluetooth",
            "network",
            "night-light",
            "audio",
            "battery"
        ]
    );
    let night = &widgets[6];
    assert_eq!(night["source"], "night-light");
    assert_eq!(night["missing_omarchy"], true);
    assert_eq!(
        night["interactions"],
        json!({"left":"popup","right":"action","scroll":"adjust"})
    );
    assert_eq!(
        night["status"],
        json!(["omarchy", "toggle", "nightlight", "--status"])
    );
    assert_eq!(
        night["action"],
        json!([
            "sh",
            "-c",
            "exec omarchy toggle nightlight </dev/null >/dev/null 2>&1"
        ])
    );
}

#[test]
fn dynamic_islands_validate_activity_and_feedback_sources() {
    let f = Fixture::new();
    f.write("widgets/music.yaml", "source: media");
    let layout = "islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [music]}
  - widgets: [music, audio]";
    let config = f.load(layout);
    assert_eq!(config["widgets"].as_array().unwrap().len(), 2);
    assert_eq!(
        config["islands"][1]["dynamic"],
        json!({"mode": "compact", "activities": ["music"]})
    );
    let feedback = layout.replace(
        "activities: [music]",
        "activities: [music], feedback: [audio], feedback_ms: 800",
    );
    assert_eq!(
        f.load(&feedback)["islands"][1]["dynamic"]["feedback_ms"],
        800
    );
    f.invalid(
        &feedback.replace("[audio]", "[music]"),
        "placed audio, brightness, night-light or weather",
    );
    f.invalid(
        &feedback.replace("[audio]", "[brightness]"),
        "placed audio, brightness, night-light or weather",
    );
    f.invalid(
        &feedback.replace("[audio]", "[audio, audio]"),
        "duplicate feedback",
    );
    let night = feedback
        .replace("[music, audio]", "[music, audio, night-light]")
        .replace("[audio]", "[audio, night-light]");
    assert_eq!(
        f.load(&night)["islands"][1]["dynamic"]["feedback"],
        json!(["audio", "night-light"])
    );
    f.invalid(&feedback.replace("800", "0"), "feedback_ms");
    let completion = feedback.replace("feedback_ms: 800", "feedback_ms: 800, completion_ms: 0");
    assert_eq!(
        f.load(&completion)["islands"][1]["dynamic"]["completion_ms"],
        0
    );
    for invalid in ["-1", "2.5", "60001", "true"] {
        f.invalid(
            &completion.replace("completion_ms: 0", &format!("completion_ms: {invalid}")),
            "completion_ms",
        );
    }
    for (options, error) in [
        ("activities: [missing]", "missing: no definition"),
        ("activities: [audio]", "dynamic activity 'audio'"),
        ("activities: [battery]", "dynamic activity 'battery'"),
        ("activities: []", "nonempty list"),
        ("activities: [music, music]", "duplicate activity"),
        ("activities: {left: [], right: []}", "nonempty list"),
        ("activities: {left: music}", "activities.left needs a list"),
        (
            "activities: {right: ['']}",
            "activities.right needs widget IDs",
        ),
        ("activities: {center: [music]}", "unknown option"),
        (
            "activities: {left: [music], right: [music]}",
            "duplicate activity",
        ),
        ("appearance: wide", "appearance must be joined"),
        ("mode: wide", "mode must be compact"),
        ("activity: music", "unknown option"),
    ] {
        f.invalid(&layout.replace("activities: [music]", options), error);
    }
    f.invalid(&layout.replace("center", "left"), "center island");
    f.invalid(
        &layout.replace("[bar.clock]", "[bar.clock, bar.workspaces]"),
        "only bar.clock",
    );
}

#[test]
fn custom_activities_share_widgets_and_watch_the_declaring_qml_file() {
    let f = Fixture::new();
    let layout = "islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [build, tally]}
  - widgets: [build]
widgets:
  build: {activity: {unit: '%'}}";
    f.write(
        "widgets/build.yaml",
        "icon: B\nstatus: [build]\nactivity: {field: done}",
    );
    f.write("widgets/tally.yaml", "icon: T\nactivity: {qml: Tally.qml}");
    f.invalid(layout, "missing activity");
    let file = f.write("widgets/Tally.qml", "QtObject {}");
    let result = f.snapshot(layout);
    watched(&result, &file);
    let config = &result["config"];
    let button = &config["widgets"][0];
    assert_eq!(button["activity"], json!({"field":"done","unit":"%"}));
    assert_eq!(button["interactions"]["left"], "popup");
    let extra = config["auxiliary"].as_array().unwrap();
    assert_eq!(extra.len(), 2);
    assert!(
        extra[1]["activity"]["qml"]
            .as_str()
            .unwrap()
            .contains("/widgets/Tally.qml?v=")
    );

    let replacement = f.write("Other.qml", "QtObject {}");
    let result = f.snapshot(&format!(
        "{layout}\n  tally: {{activity: {{qml: Other.qml}}}}"
    ));
    watched(&result, &replacement);
    assert!(
        result["config"]["auxiliary"][1]["activity"]["qml"]
            .as_str()
            .unwrap()
            .contains("/Other.qml?v=")
    );
}

#[test]
fn custom_activity_options_require_a_compatible_provider() {
    let f = Fixture::new();
    for (definition, error) in [
        ("activity: {}", "needs a status"),
        (
            "status: [read]\nactivity: {shortcut: Stop}",
            "needs an action",
        ),
        ("status: [read]\nactivity: {unit: '%'}", "needs a field"),
        ("status: [read]\nactivity: {field: 3}", "activity.field"),
        ("status: [read]\nactivity: {typo: true}", "unknown option"),
        ("activity: {qml: bad.txt}", "must name a QML file"),
        ("status: [read]\nactivity: {qml: A.qml}", "supplies its own"),
        ("source: timer\nactivity: {}", "needs a command widget"),
    ] {
        f.write("widgets/custom.yaml", &format!("icon: C\n{definition}"));
        f.invalid("islands: [{widgets: [custom]}]", error);
    }
}

#[test]
fn popup_shortcuts_share_the_visible_clock_provider() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [timer]}]\nwidgets: {timer: {interactions: {right: 'popup:bar.clock'}}}";
    for yaml in [
        layout.to_owned(),
        layout.replace("[timer]", "[timer, bar.clock]"),
    ] {
        let config = f.load(&yaml);
        let auxiliary = config["auxiliary"].as_array().unwrap();
        assert_eq!(auxiliary.len(), 1);
        assert_eq!(auxiliary[0]["id"], "bar.clock");
    }
    for yaml in [
        format!("{layout}\nbar: {{clock: {{visible: false}}}}"),
        layout.replace("[timer]", "[timer, clock]"),
    ] {
        f.invalid(&yaml, "popup target 'bar.clock'");
    }
}

#[test]
fn a_clock_shortcut_never_uses_a_same_named_alias() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [timer, other]}]
widgets:
  timer: {interactions: {right: 'popup:bar.clock'}}
  bar.clock: {use: absent}
  other: {use: absent}";
    for yaml in [
        layout.to_owned(),
        layout.replace("[timer, other]", "[bar.clock, timer, other]"),
    ] {
        f.invalid(&yaml, "Unknown definition 'absent'");
        let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
        let popup = report.incoming_shortcuts("bar.clock").next().unwrap();
        assert_eq!(popup.definition, "bar.clock");
        assert!(
            !report
                .references_to("absent")
                .any(|r| matches!(r.kind, pleat::ReferenceKind::Popup { .. }))
        );
        let errors = f.check_errors();
        assert!(!errors.contains("timer.right opens popup"), "{errors}");
        assert!(errors.contains("other  uses absent"), "{errors}");
    }

    let visible = layout.replace("[timer, other]", "[timer]");
    assert_eq!(f.load(&visible)["auxiliary"][0]["id"], "bar.clock");
    let output = Command::new(env!("CARGO_BIN_EXE_pleat"))
        .env_remove("PLEAT_PROFILE")
        .args(["check", "--config"])
        .arg(f.path("pleat.yaml"))
        .output()
        .unwrap();
    assert!(output.status.success());
    let warning = String::from_utf8(output.stderr).unwrap();
    assert!(
        warning.contains("Unplaced widget 'bar.clock' uses missing definition 'absent'"),
        "{warning}"
    );
    f.invalid(
        &format!("{visible}\nbar: {{clock: {{visible: false}}}}"),
        "popup target 'bar.clock'",
    );
    assert!(!f.check_errors().contains("Missing definition 'absent'"));
}

#[test]
fn workspace_placement_cannot_supply_a_popup() {
    Fixture::new().invalid(
        "islands: [{widgets: [bar.workspaces, timer]}]\nwidgets: {timer: {interactions: {left: 'popup:bar.workspaces'}}}",
        "popup target 'bar.workspaces'",
    );
}

#[test]
fn workspace_placement_cannot_supply_an_activity() {
    Fixture::new().invalid(
        "islands:
  - widgets: [bar.workspaces]
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [bar.workspaces]}",
        "activity 'bar.workspaces'",
    );
}

#[test]
fn activities_share_providers_with_buttons_and_popup_shortcuts() {
    let f = Fixture::new();
    f.write("widgets/focus.yaml", "source: timer");
    let layout = r#"
bar:
  clock:
    interactions: {middle: "popup:focus"}
islands:
  - position: center
    widgets: [bar.clock]
    dynamic:
      appearance: joined
      activities: [media, stopwatch, focus]
  - widgets: [stopwatch]
widgets:
  focus: {label: Study}
"#;
    for yaml in [
        layout.to_owned(),
        layout.replace(
            "[media, stopwatch, focus]",
            "{left: [media], right: [stopwatch, focus]}",
        ),
    ] {
        let config = f.load(&yaml);
        let extra = config["auxiliary"].as_array().unwrap();
        assert_eq!(
            extra.iter().map(|w| &w["id"]).collect::<Vec<_>>(),
            ["bar.clock", "focus", "media"]
        );
        assert_eq!(extra[1]["label"], "Study");
        assert_eq!(config["widgets"].as_array().unwrap().len(), 1);
        assert_eq!(config["widgets"][0]["id"], "stopwatch");
    }
    let catalogue = f.run("widgets");
    let entries = catalogue.as_array().unwrap();
    let focus = entries.iter().find(|e| e["id"] == "focus").unwrap();
    assert_eq!(focus["placed"], false);
    assert_eq!(focus["activity"], true);
    assert_eq!(entries[0]["activity"], true);
}

#[test]
fn local_widget_has_same_overrides_as_audio() {
    let f = Fixture::new();
    f.write(
        "widgets/reading.yaml",
        r##"icon: R
action: [notify-send, "Reading time"]
"##,
    );
    let config = f.load(
        r##"
islands:
  - widgets: [audio, reading]
widgets:
  audio: {size: 16, color: "#ffb47f"}
  reading: {size: 16, color: "#ffb47f"}
"##,
    );
    let widgets = config["widgets"].as_array().unwrap();
    assert_eq!(widgets.len(), 2);
    assert_eq!(widgets[1]["action"], json!(["notify-send", "Reading time"]));
    for w in widgets {
        assert_eq!(w["size"], 16);
        assert_eq!(w["color"], "#ffb47f");
    }
}

#[test]
fn local_definition_wins_and_keeps_order() {
    let f = Fixture::new();
    f.write(
        "widgets/night-light.yaml",
        r##"icon: N
action: [my-toggle]
"##,
    );
    let config = f.load("islands: [{widgets: [battery, night-light]}]");
    let widgets = &config["widgets"];
    assert_eq!(widgets[0]["source"], "battery");
    assert_eq!(widgets[1]["action"], json!(["my-toggle"]));
    assert!(widgets[1].get("status").is_none());
}

#[test]
fn catalogue_includes_unplaced_widgets_without_running_them() {
    let f = Fixture::new();
    let marker = f.path("ran");
    f.write(
        "widgets/reading.yaml",
        &format!(
            "icon: R\nstatus: [touch, \"{}\"]\naction: [\"true\"]",
            marker.display()
        ),
    );
    f.write("widgets/broken.yaml", "icon: [");
    let config = f.load("islands: [{widgets: [audio]}]");
    let rows = f.run("widgets");
    let entry = |name: &str| {
        rows.as_array()
            .unwrap()
            .iter()
            .find(|r| r["id"] == name)
            .unwrap()
    };
    assert_eq!(entry("audio")["settings"], config["widgets"][0]);
    assert_eq!(entry("audio")["placed"], true);
    assert_eq!(entry("reading")["placed"], false);
    assert!(
        entry("broken")["error"]
            .as_str()
            .unwrap()
            .contains("broken.yaml")
    );
    assert!(!marker.exists());
}

#[test]
fn shared_style_then_individual_override() {
    let f = Fixture::new();
    f.write(
        "widgets/reading.yaml",
        r##"icon: R
size: 12
action: ["true"]"##,
    );
    let config = f.load(
        r##"
defaults: {size: 18, opacity: 0.8}
islands: [{widgets: [reading, audio]}]
widgets:
  audio: {size: 20}
"##,
    );
    let widgets = &config["widgets"];
    assert_eq!(widgets[0]["size"], 18);
    assert_eq!(widgets[1]["size"], 20);
    assert_eq!(widgets[0]["opacity"], widgets[1]["opacity"]);
    assert_eq!(widgets[0]["opacity"], 0.8);
}

#[test]
fn duplicate_keys_and_invalid_opacity_never_publish_a_partial_config() {
    let f = Fixture::new();
    for (extra, message) in [
        ("defaults: {opacity: -1}", "opacity"),
        ("defaults: {size: 18, size: 16}", "duplicate key"),
    ] {
        let result = f.invalid(
            &format!("islands: [{{widgets: [audio]}}]\n{extra}"),
            message,
        );
        watched(&result, &f.path("pleat.yaml"));
    }
}

#[test]
fn palette_and_explicit_override() {
    let f = Fixture::new();
    f.write(
        "omarchy/current/theme/colors.toml",
        r##"background = "#121212"
accent = "#ffff00""##,
    );
    let config = f.load(
        r##"islands: [{widgets: [network]}]
theme: {accent: "#abcdef"}"##,
    );
    assert_eq!(config["theme"]["paper"], "#121212");
    assert_eq!(config["theme"]["accent"], "#abcdef");
}

#[test]
fn battery_warnings_keep_colour_on_monochrome_themes() {
    let f = Fixture::new();
    f.write(
        "omarchy/current/theme/colors.toml",
        "yellow = '#cecece'\nred = '#A4a4A4'",
    );
    let theme = f.load("islands: []");
    let palette = &theme["theme"]["palette"];
    assert_eq!(palette["yellow"], "#cecece");
    assert_eq!(palette["red"], "#A4a4A4");
    assert_eq!(palette["battery_low"], "#ffcd75");
    assert_eq!(palette["battery_critical"], "#ef7777");
    let custom =
        f.load("islands: []\ntheme: {palette: {yellow: '#bbbbbb', battery_critical: '#ff2200'}}");
    assert_eq!(custom["theme"]["palette"]["battery_low"], "#bbbbbb");
    assert_eq!(custom["theme"]["palette"]["battery_critical"], "#ff2200");
}

#[test]
fn invalid_layouts_and_command_strings_are_rejected() {
    let f = Fixture::new();
    f.write(
        "widgets/bad.yaml",
        r##"icon: B
action: echo hello"##,
    );
    for (names, reason) in [
        ("missing", "no definition"),
        ("audio, audio", "duplicate"),
        ("../other", "invalid widget"),
        ("bad", "list of command arguments"),
    ] {
        f.invalid(&format!("islands: [{{widgets: [{names}]}}]"), reason);
    }
}

#[test]
fn nested_overrides_preserve_other_controls_and_catalogue_settings() {
    let f = Fixture::new();
    let config = f.load(
        r##"
islands: [{widgets: [night-light, audio]}]
defaults: {popup: {duration: 350}}
widgets:
  night-light:
    popup: {width: 360, height: 245}
    slider: {step: 250}
    interactions: {right: none, middle: popup}
  audio:
    popup: {duration: 0}
"##,
    );
    let night = &config["widgets"][0];
    assert_eq!(
        night["popup"],
        json!({"width":360,"height":245,"duration":350})
    );
    assert_eq!(night["slider"]["field"], "temperature");
    assert_eq!(night["slider"]["step"], 250);
    assert_eq!(
        night["interactions"],
        json!({"left":"popup","right":"none","middle":"popup","scroll":"adjust"})
    );
    assert_ne!(night["icon"], night["active_icon"]);
    assert_eq!(
        config["widgets"][1]["popup"],
        json!({"width":322,"duration":0})
    );
    assert_eq!(&f.run("widgets")[0]["settings"], night);
}

#[test]
fn missing_panel_and_invalid_controls_are_rejected_before_publication() {
    let f = Fixture::new();
    for (name, settings, message) in [
        (
            "network",
            "interactions: {left: action}",
            "interactions.left",
        ),
        (
            "battery",
            "interactions: {scroll: adjust}",
            "interactions.scroll",
        ),
        ("audio", "popup: {width: -1}", "popup.width"),
        ("audio", "popup: {duration: false}", "popup.duration"),
        ("night-light", "slider: {min: 5500}", "min < max"),
        ("night-light", "slider: {step: 0}", "positive step"),
        ("night-light", "slider: {set: [example]}", "{value}"),
        ("night-light", "slider: {colors: [blue]}", "colors"),
        ("night-light", "popup: {qml: missing.qml}", "missing popup"),
    ] {
        let result = f.invalid(
            &format!("islands: [{{widgets: [{name}]}}]\nwidgets:\n  {name}:\n    {settings}"),
            message,
        );
        if message == "missing popup" {
            watched(&result, &f.path("missing.qml"));
        }
    }
}

fn image_path(url: &Value) -> &str {
    let (path, version) = url.as_str().unwrap().split_once("?v=").unwrap();
    assert!(!version.is_empty());
    path
}

#[test]
fn icon_paths_are_relative_to_each_yaml_file() {
    let f = Fixture::new();
    f.write(
        "widgets/reading.yaml",
        r##"icon: "./book #1.svg"
active_icon: ./open.png
action: ["true"]"##,
    );
    let yaml = r##"
islands: [{widgets: [reading]}]
widgets:
  reading: {icon: "./book #1.svg"}
"##;
    let original = f.write("widgets/book #1.svg", "");
    let active = f.write("widgets/open.png", "");
    let result = f.snapshot(yaml);
    watched(&result, &f.path("book #1.svg"));
    watched(&result, &original);
    let spec = &result["config"]["widgets"][0];
    assert_eq!(spec["icon"], "./book #1.svg");
    assert_eq!(spec["icons"]["icon"].as_array().unwrap().len(), 1);
    assert_eq!(
        image_path(&spec["icons"]["active_icon"][0]),
        format!("file://{}", active.display())
    );
    f.write("book #1.svg", "");
    let config = f.load(yaml);
    let icons = config["widgets"][0]["icons"]["icon"].as_array().unwrap();
    let root = f.root.path().display();
    assert_eq!(
        icons.iter().map(image_path).collect::<Vec<_>>(),
        [
            format!("file://{root}/book%20%231.svg"),
            format!("file://{root}/widgets/book%20%231.svg")
        ]
    );
}

#[test]
fn icon_symlink_loop_keeps_the_widget_fallback() {
    let f = Fixture::new();
    f.write(
        "widgets/reading.yaml",
        r##"icon: R
action: ["true"]"##,
    );
    symlink("loop.svg", f.path("loop.svg")).unwrap();
    assert_eq!(
        f.load(
            r##"
islands: [{widgets: [reading]}]
widgets: {reading: {icon: "./loop.svg"}}
"##
        )["widgets"][0]["icons"]["icon"],
        json!(["R"])
    );
}

#[test]
fn app_icon_honours_user_desktop_entry_and_absolute_icon_path() {
    let f = Fixture::new();
    let asset = f.write("user icon.svg", "");
    let entry = f.write(
        "applications/reader.desktop",
        &format!(
            "[Desktop Entry]\nExec=reader %u\nIcon={}\n[Desktop Action Read]\nIcon=other",
            asset.display()
        ),
    );
    let result = f.snapshot(
        r##"
islands: [{widgets: [audio]}]
widgets: {audio: {icon: "app:reader.desktop"}}
"##,
    );
    watched(&result, &entry);
    let choices = &result["config"]["widgets"][0]["icons"]["icon"];
    assert_eq!(
        image_path(&choices[0]),
        format!("file://{}/user%20icon.svg", f.root.path().display())
    );
    assert_eq!(choices[1], "app:reader");
}

#[test]
fn nested_desktop_id_precedes_system_entry_and_decodes_icon() {
    let f = Fixture::new();
    let root = f.root.path().display();
    f.write("reader icon.svg", "");
    let entry = f.write(
        "applications/my-vendor/tools/org.example.Reader.desktop",
        &format!("[Desktop Entry]\nIcon={root}/reader\\sicon.svg\n"),
    );
    f.write(
        "system/applications/my-vendor-tools-org.example.Reader.desktop",
        r##"[Desktop Entry]
Icon=other"##,
    );
    let result = f.snapshot(
        r##"
islands: [{widgets: [audio]}]
widgets: {audio: {icon: "app:my-vendor-tools-org.example.Reader"}}
"##,
    );
    watched(&result, &entry);
    assert_eq!(
        image_path(&result["config"]["widgets"][0]["icons"]["icon"][0]),
        format!("file://{root}/reader%20icon.svg")
    );
}

#[test]
fn malformed_icon_references_are_configuration_errors() {
    let f = Fixture::new();
    for value in [
        " ",
        "app:",
        "app:../broken",
        "https://example.org/icon.svg",
        "./broken.txt",
    ] {
        f.invalid(
            &format!(
                "islands: [{{widgets: [audio]}}]\nwidgets:\n  audio:\n    active_icon: '{value}'"
            ),
            "audio.active_icon",
        );
    }
}

#[test]
fn media_queue_swipes_merge_and_validate_per_direction() {
    let f = Fixture::new();
    f.write(
        "widgets/music.yaml",
        "source: media\nqueue: {swipe_left: play_last}",
    );
    let layout = "islands: [{widgets: [music]}]\nwidgets: {music: {queue: {swipe_right: none}}}";
    assert_eq!(
        f.load(layout)["widgets"][0]["queue"],
        json!({"swipe_left":"play_last","swipe_right":"none"})
    );
    f.invalid(&layout.replace("none", "skip"), "queue.swipe_right");
    f.invalid(
        &layout.replace("swipe_right", "swipe_up"),
        "unknown option 'swipe_up'",
    );
    f.invalid(&layout.replace("music", "battery"), "needs a media widget");
}

#[test]
fn media_exposes_playback_and_popup_bindings_to_custom_widgets() {
    let f = Fixture::new();
    f.write(
        "widgets/music.yaml",
        "source: media\ninteractions: {right: none, middle: action}",
    );
    let layout = "islands: [{widgets: [media, music]}]";
    let config = f.load(layout);
    let widgets = &config["widgets"];
    assert_eq!(widgets[0]["source"], "media");
    assert_eq!(
        widgets[0]["interactions"],
        json!({"left":"popup","right":"action"})
    );
    assert_eq!(
        widgets[1]["interactions"],
        json!({"left":"popup","right":"none","middle":"action"})
    );
    f.write("widgets/music.yaml", "source: media\naction: [echo]");
    f.invalid(layout, "only command widgets");
}

#[test]
fn tray_opens_a_native_popup_without_a_command() {
    let f = Fixture::new();
    f.write("widgets/apps.yaml", "source: tray");
    let layout = "islands: [{widgets: [tray, apps]}]";
    let config = f.load(layout);
    for widget in config["widgets"].as_array().unwrap() {
        assert_eq!(widget["source"], "tray");
        assert_eq!(widget["interactions"], json!({"left": "popup"}));
        assert_eq!(widget["popup"], json!({}));
    }
    f.write("widgets/apps.yaml", "source: tray\nstatus: [echo]");
    f.invalid(layout, "only command widgets");
}

#[test]
fn notifications_detect_omarchy_and_expose_the_same_controls_to_custom_widgets() {
    let mut f = Fixture::new();
    f.isolated_path = true;
    f.write(
        "widgets/bell.yaml",
        "source: notifications\ninteractions: {middle: action, right: none}",
    );
    let layout = "islands: [{widgets: [notifications, bell]}]";
    assert_eq!(f.load(layout)["widgets"][0]["omarchy_shell"], false);
    symlink("/bin/true", f.path("omarchy-shell")).unwrap();
    let config = f.load(layout);
    let widgets = &config["widgets"];
    assert_eq!(
        widgets[0]["interactions"],
        json!({"left":"popup","right":"action"})
    );
    assert_eq!(widgets[1]["omarchy_shell"], true);
    assert_eq!(
        widgets[1]["interactions"],
        json!({"left":"popup","middle":"action","right":"none"})
    );
    f.write("widgets/bell.yaml", "source: notifications\naction: [echo]");
    f.invalid(layout, "only command widgets");
}

#[test]
fn trackpad_speed_supports_a_shared_default_and_widget_overrides() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [notifications, network, media]}]";
    assert_eq!(f.load(layout)["trackpad_speed"], 2.0);
    let custom = f.load(&format!(
        "{layout}\ntrackpad_speed: 2.5\nwidgets: {{notifications: {{trackpad_speed: 1.5}}, network: {{trackpad_speed: 1}}}}"
    ));
    assert_eq!(custom["trackpad_speed"], 2.5);
    assert_eq!(custom["widgets"][0]["trackpad_speed"], 1.5);
    assert_eq!(custom["widgets"][1]["trackpad_speed"], 1);
    for speed in ["0", "-1", "fast", "null"] {
        f.invalid(
            &format!("{layout}\ntrackpad_speed: {speed}"),
            "trackpad_speed",
        );
        f.invalid(
            &format!("{layout}\nwidgets: {{network: {{trackpad_speed: {speed}}}}}"),
            "trackpad_speed",
        );
    }
}

#[test]
fn brightness_supports_scroll_and_custom_indicators() {
    let f = Fixture::new();
    f.write("widgets/screen.yaml", "source: brightness");
    let layout = "islands: [{widgets: [brightness, screen]}]";
    let config = f.load(layout);
    let brightness = &config["widgets"][0];
    assert_eq!(brightness["source"], "brightness");
    assert_eq!(
        brightness["interactions"],
        json!({"left":"popup", "scroll":"adjust"})
    );
    assert_eq!(
        config["widgets"][1]["interactions"],
        json!({"scroll":"adjust"})
    );
    let custom = f.load(&format!(
        "{layout}\nwidgets:\n  screen:\n    display_device: intel_backlight\n    keyboard_device: dell::kbd_backlight"
    ));
    assert_eq!(custom["widgets"][1]["display_device"], "intel_backlight");
    assert_eq!(
        custom["widgets"][1]["keyboard_device"],
        "dell::kbd_backlight"
    );
    f.invalid(
        &format!("{layout}\nwidgets: {{screen: {{display_device: '*'}}}}"),
        "exact brightness device",
    );
    f.write("widgets/screen.yaml", "source: brightness\nstatus: [echo]");
    f.invalid(layout, "only command widgets");
}

#[test]
fn bluetooth_uses_host_power_control_and_supports_custom_indicators() {
    let mut f = Fixture::new();
    f.isolated_path = true;
    f.write("widgets/radio.yaml", "source: bluetooth");
    let layout = "islands: [{widgets: [bluetooth, radio]}]";
    let config = f.load(layout);
    let bluetooth = &config["widgets"][0];
    assert_eq!(bluetooth["source"], "bluetooth");
    assert!(bluetooth.get("power_command").is_none());
    assert_eq!(bluetooth["interactions"], json!({"left":"popup"}));
    assert_eq!(config["widgets"][1]["interactions"], json!({}));
    symlink("/bin/true", f.path("omarchy-bluetooth-power")).unwrap();
    assert_eq!(
        f.load(layout)["widgets"][0]["power_command"],
        json!(["omarchy-bluetooth-power"])
    );
    f.write("widgets/radio.yaml", "source: bluetooth\naction: [echo]");
    f.invalid(layout, "only command widgets");
}

#[test]
fn battery_popup_and_profile_command_follow_the_host() {
    let mut f = Fixture::new();
    f.isolated_path = true;
    for (installed, command) in [
        (false, json!(["powerprofilesctl", "set"])),
        (true, json!(["omarchy-powerprofiles-set", "autodetect"])),
    ] {
        if installed {
            symlink("/bin/true", f.path("omarchy-powerprofiles-set")).unwrap();
        }
        let config = f.load("islands: [{widgets: [battery]}]");
        let battery = &config["widgets"][0];
        assert_eq!(battery["profile_command"], command);
        assert_eq!(battery["interactions"], json!({"left":"popup"}));
    }
}

#[test]
fn selection_overrides_keep_the_command_and_validate_options() {
    let f = Fixture::new();
    f.write(
        "widgets/mode.yaml",
        r##"
icon: M
status: [mode, status]
selection:
  field: mode
  options: {quiet: Quiet, normal: Normal}
  set: [mode, set, "{value}"]
"##,
    );
    let layout = |fields: &str| {
        format!("islands: [{{widgets: [mode]}}]\nwidgets:\n  mode:\n    selection: {fields}")
    };
    let config = f.load(&layout("{label: Mode}"));
    let widget = &config["widgets"][0];
    assert_eq!(widget["interactions"], json!({"left":"popup"}));
    assert_eq!(
        widget["selection"]["set"],
        json!(["mode", "set", "{value}"])
    );
    assert_eq!(widget["selection"]["options"]["quiet"], "Quiet");
    let mixed = f.load(&layout(
        r#"{options: {"10": Ten, auto: Auto, "2": Two, "1": One}}"#,
    ));
    let selection = &mixed["widgets"][0]["selection"];
    assert_eq!(selection["options"]["10"], "Ten");
    assert_eq!(selection["order"], json!(["10", "auto", "2", "1"]));
    for invalid in [
        "{options: {}}",
        "{options: {q: 8}}",
        "{set: [mode, set]}",
        "{field: enabled}",
    ] {
        f.invalid(&layout(invalid), "mode.selection");
    }
}

#[test]
fn islands_scope_styles_and_preserve_custom_widget_ids() {
    let f = Fixture::new();
    f.write(
        "widgets/clock.yaml",
        r##"icon: C
action: [date]"##,
    );
    let config = f.load(
        r##"
bar:
  gap: 12
  radius: 10
  workspaces: {visible: false}
islands:
  - id: info
    position: center
    widgets: [bar.clock, clock]
    defaults: {size: 15}
  - id: controls
    position: left
    widgets: [network, audio]
    defaults: {size: 22, popup: {radius: 12}}
widgets:
  audio: {size: 20}
"##,
    );
    let islands = config["islands"].as_array().unwrap();
    assert_eq!(
        islands.iter().map(|g| &g["id"]).collect::<Vec<_>>(),
        ["info", "controls"]
    );
    assert_eq!(islands[0]["style"]["radius"], 10);
    let widgets = config["widgets"].as_array().unwrap();
    assert_eq!(
        widgets
            .iter()
            .map(|w| (w["id"].as_str().unwrap(), w["size"].as_u64().unwrap()))
            .collect::<Vec<_>>(),
        [("clock", 15), ("network", 22), ("audio", 20)]
    );
    assert_eq!(widgets[1]["popup"]["radius"], 12);
    assert_eq!(widgets[1]["interactions"]["left"], "popup");
    assert_eq!(widgets[2]["popup"]["radius"], 12);
}

#[test]
fn layout_rejects_conflicting_placements() {
    let f = Fixture::new();
    for (options, reason) in [
        (
            "[{widgets: [audio]}, {widgets: [audio]}]",
            "duplicate widget",
        ),
        ("[{widgets: [bar.clock, bar.clock]}]", "duplicate widget"),
        (
            "[{id: a, widgets: [audio]}, {id: a, widgets: [network]}]",
            "duplicate island",
        ),
        ("[{shape: unknown, widgets: [audio]}]", "shape"),
        ("[{position: top, widgets: [audio]}]", "position"),
        ("[{widgets: []}]", "nonempty"),
        (
            "[{widgets: [bar.clock]}]\nbar: {clock: {visible: false}}",
            "hidden",
        ),
        ("[]\nbar: {workspaces: {indicator: five}}", "indicator"),
        (
            "[]\nbar: {workspaces: {visible: false}, clock: {visible: false}}",
            "visible island",
        ),
    ] {
        f.invalid(&format!("islands: {options}"), reason);
    }
}

#[test]
fn placement_errors_point_to_the_files_that_supplied_the_conflict() {
    let f = Fixture::new();
    f.write("placed.yaml", "islands:\n  - widgets:\n      - bar.clock");
    let result = f.invalid(
        "imports: [placed.yaml]\nbar:\n  clock: {visible: false}",
        "hidden",
    );
    let error = result["error"].as_str().unwrap();
    for site in [
        "placed.yaml: line 3: islands[0].widgets[0]",
        "pleat.yaml: line 3: bar.clock.visible",
    ] {
        assert!(error.contains(site), "{error}");
    }
    f.write(
        "placed.yaml",
        "islands:\n  - id: bar.clock\n    widgets: [audio]",
    );
    f.invalid(
        "imports: [placed.yaml]",
        "placed.yaml: line 2: islands[0].id duplicate island ID",
    );
    f.write("placed.yaml", "islands: []");
    f.invalid(
        "imports: [placed.yaml]\nbar: {workspaces: {visible: false}, clock: {visible: false}}",
        "placed.yaml: line 1: islands",
    );
}

#[test]
fn workspace_styles_and_navigation_are_validated() {
    let f = Fixture::new();
    let layout = |fields: &str| format!("islands: []\nbar:\n  workspaces: {{{fields}}}");
    let config = f.load(&layout(
        "indicator: custom, count: 8, labels: {1: Code, '2': '󰈹'}, preview: windows, scroll: true, trackpad_speed: 1.5, show_occupancy: false, urgent_color: orange",
    ));
    let strip = &config["bar"]["workspaces"];
    assert_eq!(strip["labels"], json!({"1":"Code","2":"󰈹"}));
    assert_eq!(strip["urgent_color"], config["theme"]["palette"]["orange"]);
    for mode in ["fixed", "occupied", "dynamic"] {
        f.load(&layout(&format!("visibility: {mode}")));
    }
    for field in [
        "visibility: all",
        "count: 0",
        "count: 1.5",
        "preview: true",
        "labels: {0: Code}",
        "labels: {1: ''}",
        "scroll: 1",
        "trackpad_speed: 0",
        "show_occupancy: 5",
    ] {
        f.invalid(&layout(field), "bar.workspaces");
    }
    f.invalid(&layout("labels: {1: A, '1': B}"), "duplicate");
    f.invalid("bar: {1: bad}", "text key");
}

#[test]
fn clock_and_workspaces_can_run_without_status_providers() {
    let f = Fixture::new();
    let config = f.load("islands: []");
    assert_eq!(config["widgets"], json!([]));
    let groups = config["islands"].as_array().unwrap();
    assert_eq!(groups.len(), 2);
    assert_eq!(groups[0]["widgets"], json!(["bar.workspaces"]));
    assert_eq!(groups[1]["widgets"], json!(["bar.clock"]));
}

#[test]
fn presets_states_and_panel_fields_follow_the_same_cascade() {
    let f = Fixture::new();
    f.write("widgets/network.yaml", "source: network");
    f.write(
        "widgets/light.yaml",
        r##"
icon: L
size: 14
color: red
states: {open: {border_width: 1}}
popup: {width: 300, radius: 8, duration: 220}
"##,
    );
    let config = f.load(
        r##"
theme:
  palette: {peach: "#ffbb88"}
styles:
  quiet:
    size: 16
    color: muted
    states: {open: {color: paper, background: accent}}
    popup: {radius: 13, accent: peach}
defaults: {style: quiet, size: 17}
islands:
  - widgets: [light, network]
    defaults:
      size: 19
      states: {open: {background: blue}}
      popup: {width: 350}
widgets:
  light:
    color: peach
    states: {open: {color: ink}}
    popup: {radius: 16}
"##,
    );
    let theme = &config["theme"];
    let light = &config["widgets"][0];
    let network = &config["widgets"][1];
    assert_eq!(light["size"], 19);
    assert_eq!(light["color"], "#ffbb88");
    assert_eq!(
        light["states"]["open"],
        json!({"color":theme["ink"],"border_width":1,"background":theme["palette"]["blue"]})
    );
    assert_eq!(
        light["popup"],
        json!({"width":350,"duration":220,"radius":16,"accent":"#ffbb88"})
    );
    assert!(network.get("popup").is_none());
    assert_eq!(network["interactions"], json!({}));
    let entries = f.run("widgets");
    let settings = |id: &str| {
        &entries
            .as_array()
            .unwrap()
            .iter()
            .find(|e| e["id"] == id)
            .unwrap()["settings"]
    };
    assert_eq!(settings("light"), light);
    assert_eq!(settings("audio")["size"], 17);
}

#[test]
fn surface_inheritance_and_omarchy_palette() {
    let f = Fixture::new();
    let palette = f.write(
        "omarchy/current/theme/colors.toml",
        r##"orange = "#ad8056"
accent = "#ffff00""##,
    );
    let result = f.snapshot(
        r##"
bar:
  height: 42
  radius: 16
  background: [orange, accent]
  clock: {radius: 10, letter_spacing: 1.25}
islands: [{widgets: [audio], gap: 8, background: transparent}]
"##,
    );
    watched(&result, &palette);
    let config = &result["config"];
    assert_eq!(
        config["bar"]["workspaces"]["background"],
        json!(["#ad8056", "#ffff00"])
    );
    assert_eq!(config["bar"]["clock"]["radius"], 10);
    assert_eq!(
        config["islands"].as_array().unwrap().last().unwrap()["style"],
        json!({"radius":16,"gap":8,"background":"#00000000"})
    );
}

#[test]
fn bad_styles_never_publish_a_partial_layout() {
    let f = Fixture::new();
    for (extra, reason) in [
        ("theme: {palette: {paper: '#112233'}}", "reserved"),
        ("bar: {height: true}", "bar.height"),
        ("bar: {clock: {font_weight: 1100}}", "font_weight"),
        ("styles: {broken: {background: [ink]}}", "gradient"),
        ("defaults: {style: missing}", "unknown style"),
        ("defaults: {color: missing}", "unknown color"),
        ("defaults: {states: {hover: {padding: 10}}}", "padding"),
        ("defaults: {states: {wrong: {opacity: 0}}}", "wrong"),
        ("defaults: {popup: {duration: -1}}", "duration"),
        ("defaults: {popup: {qml: Bad.qml}}", "qml"),
        (
            "defaults: {rules: [{when: {x: {lt: true}}, set: {color: ink}}]}",
            "number",
        ),
        (
            "defaults: {rules: [{when: {x: 0}, set: {size: 22}}]}",
            "size",
        ),
    ] {
        f.invalid(&format!("islands: [{{widgets: [audio]}}]\n{extra}"), reason);
    }
}

#[test]
fn yaml_keeps_words_and_times_as_text_in_both_files() {
    let f = Fixture::new();
    f.write(
        "widgets/reading.yaml",
        r#"
label: off
icon: N
active_icon: Y
status: [reader, status]
selection:
  field: mode
  options: {on: yes, off: no}
  set: [reader, mode, "{value}"]
"#,
    );
    let config = f.load(
        r#"
islands: [{widgets: [reading]}]
reduced_motion: true
bar: {clock: {visible: false}}
defaults: {show_label: true}
widgets: {reading: {fallback: 12:30}}
"#,
    );
    assert_eq!(config["reduced"], true);
    assert_eq!(config["bar"]["clock"]["visible"], false);
    let reading = &config["widgets"][0];
    assert_eq!(reading["label"], "off");
    assert_eq!(reading["fallback"], "12:30");
    assert_eq!(reading["icon"], "N");
    assert_eq!(reading["active_icon"], "Y");
    assert_eq!(
        reading["selection"]["options"],
        json!({"on":"yes","off":"no"})
    );
    assert_eq!(reading["selection"]["order"], json!(["on", "off"]));
    assert_eq!(f.run("widgets")[0]["settings"], *reading);
    for v in ["yes", "off", "NO", "On", "'true'"] {
        f.invalid(
            &format!("islands: []\nreduced_motion: {v}"),
            "true or false",
        );
    }
}

#[test]
fn yaml_requires_text_keys_and_preserves_merges() {
    let f = Fixture::new();
    for key in [
        "123", "0xF", "false", "True", "null", "Null", "~", "1e3", "0o12",
    ] {
        f.invalid(
            &format!("islands: []\nstyles: {{{key}: {{size: 18}}}}"),
            "text key",
        );
    }
    let config = f.load(
        r#"
styles: {"123": &base {size: 18, opacity: 0.5}}
defaults: {<<: *base, size: 16}
islands: [{widgets: [audio]}]
"#,
    );
    assert_eq!(config["widgets"][0]["size"], 16);
    assert_eq!(config["widgets"][0]["opacity"], 0.5);
}

#[test]
fn slider_cannot_reuse_the_boolean_status_field() {
    let f = Fixture::new();
    f.invalid(
        "islands: [{widgets: [night-light]}]\nwidgets: {night-light: {slider: {field: enabled}}}",
        "night-light.slider.field",
    );
    let entries = f.run("widgets");
    assert_eq!(entries[0]["id"], "night-light");
    assert!(
        entries[0]["error"]
            .as_str()
            .unwrap()
            .contains("slider.field")
    );
    assert!(entries[0].get("settings").is_none());
}

#[test]
fn overrides_require_a_widget_mapping_on_disk() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [reader]}]\nwidgets: {reader: {icon: R, action: [echo]}}";
    for invalid in ["", "  \n# paused\n", "---\n", "null", "[]", "text"] {
        let file = f.write("widgets/reader.yaml", invalid);
        let snapshot = f.invalid(layout, "must be a mapping");
        watched(&snapshot, &file);
        let listing = f.run("widgets");
        assert!(
            listing[0]["error"]
                .as_str()
                .unwrap()
                .contains("reader.yaml")
        );
    }
    f.write("widgets/reader.yaml", "{}");
    assert_eq!(f.load(layout)["widgets"][0]["icon"], "R");
}

#[test]
fn yaml_merges_follow_source_order_then_explicit_fields() {
    let f = Fixture::new();
    let config = f.load(
        r#"
islands: [{widgets: [audio]}]
bar: {<<: [{gap: 1}, {gap: 2}]}
styles:
  quiet: &quiet {opacity: 0.3, size: 12}
  loud: &loud {opacity: 0.9, size: 20}
defaults:
  size: 16
  <<:
    - *quiet
    - *loud
  rules: [{when: {"<<": literal}, set: {color: red}}]
"#,
    );
    assert_eq!(config["bar"]["gap"], 2);
    let widget = &config["widgets"][0];
    assert_eq!(widget["opacity"], 0.9);
    assert_eq!(widget["size"], 16);
    assert_eq!(widget["rules"][0]["when"]["<<"], "literal");
    f.invalid("islands: []\nbar: {<<: [1]}", "mapping");
}

#[test]
fn repeated_merge_directives_apply_in_order_without_masking_duplicates() {
    let f = Fixture::new();
    let config = f.load("islands: []\nbar: {<<: {gap: 1}, <<: {edge: 2}}");
    assert_eq!(config["bar"]["gap"], 1);
    assert_eq!(config["bar"]["edge"], 2);

    let config = f.load(
        "islands: []\nbar:\n  top: 9\n  <<: &first {gap: 1, top: 2}\n  <<: [*first, {gap: 4}]",
    );
    assert_eq!(config["bar"]["gap"], 4);
    assert_eq!(config["bar"]["top"], 9);
    f.invalid(
        "islands: []\nbar: {gap: 1, <<: {edge: 2}, <<: {top: 3}, gap: 4}",
        "duplicate key 'gap'",
    );
}

#[test]
fn yaml_uses_decimal_padding_explicit_octal_and_scientific_notation() {
    let f = Fixture::new();
    let config = f.load(
        r#"
islands: [{widgets: [network]}]
defaults:
  rules:
    - when:
        mode: 1e3
        tagged: !!float 1e3
        rate: 1.2E3
        signed: -1e-3
        decimal: 1.2e+3
        quoted: "1.2e+3"
        padded_decimal: 012
        octal: 0o12
        padded: 08
        fraction: -.5
        time: 12:30
      set: {color: red}
"#,
    );
    let conditions = &config["widgets"][0]["rules"][0]["when"];
    assert_eq!(
        conditions,
        &json!({
            "mode": 1000.0, "tagged": 1000.0, "rate": 1200.0, "signed": -0.001,
            "decimal": 1200.0, "quoted": "1.2e+3", "octal": 10,
            "padded_decimal": 12, "padded": 8, "fraction": -0.5, "time": "12:30"
        })
    );
}

#[test]
fn battery_profile_helper_must_be_executable_by_the_current_user() {
    use std::os::unix::fs::PermissionsExt;

    let mut f = Fixture::new();
    f.isolated_path = true;
    let helper = f.write("omarchy-powerprofiles-set", "#!/bin/sh\nexit 0\n");
    // Only other users have execute permission. Root can still run it.
    fs::set_permissions(&helper, fs::Permissions::from_mode(0o601)).unwrap();
    let executable = Command::new(&helper).status().is_ok();
    let config = f.load("islands: [{widgets: [battery]}]");
    let expected = if executable {
        json!(["omarchy-powerprofiles-set", "autodetect"])
    } else {
        json!(["powerprofilesctl", "set"])
    };
    assert_eq!(config["widgets"][0]["profile_command"], expected);
}

#[test]
fn yaml_numeric_rules_preserve_fractional_readings_and_quoted_text() {
    let f = Fixture::new();
    let layout = r#"
islands: [{widgets: [audio]}]
defaults:
  rules:
    - when:
        level: 1.0_1
        elapsed: 12:30.5
        negative: -1:02:03.4_5
        subminute: 0:01.5
        scaled: 1_0.2_5e+1
        tagged: !!float 70.05
        unsigned_exponent: 1.0_1e3
        label: "1.0_1"
        timestamp: "12:30.5"
        invalid: 12:60.5
        name: cpu_1.0
      set: {color: red}
"#;
    let config = f.load(layout);
    let expected = json!({
        "level":"1.0_1", "elapsed":"12:30.5", "negative":"-1:02:03.4_5",
        "subminute":"0:01.5", "scaled":"1_0.2_5e+1", "label":"1.0_1",
        "tagged":70.05, "unsigned_exponent":"1.0_1e3",
        "timestamp":"12:30.5", "invalid":"12:60.5", "name":"cpu_1.0"
    });
    assert_eq!(config["widgets"][0]["rules"][0]["when"], expected);
    assert_eq!(
        f.run("widgets")[0]["settings"]["rules"][0]["when"],
        expected
    );
    let bar = f.load("islands: []\nbar: {gap: 012, edge: 008}");
    assert_eq!(bar["bar"]["gap"], 12);
    assert_eq!(bar["bar"]["edge"], 8);
}

#[test]
fn time_widgets_are_independent_and_popup_targets_are_shared() {
    let f = Fixture::new();
    let settings = f.load(
        r#"
bar:
  clock:
    format: "HH:mm:ss"
    interactions: {left: "popup:calendar", middle: "popup:timer"}
islands: [{widgets: [bar.clock, timer, stopwatch, world-clock]}]
widgets:
  calendar: {week_start: sunday, format: "ddd d", popup: {width: 310}}
  stopwatch: {interactions: {middle: "popup:calendar"}}
"#,
    );
    let extra = settings["auxiliary"].as_array().unwrap();
    assert_eq!(extra.len(), 2);
    assert_eq!(extra[0]["id"], "bar.clock");
    assert_eq!(extra[0]["format"], "HH:mm:ss");
    assert_eq!(extra[0]["interactions"]["right"], "action");
    assert_eq!(extra[1]["id"], "calendar");
    assert!(extra[1]["interactions"]["right"].is_null());
    assert_eq!(extra[1]["week_start"], "sunday");
    assert_eq!(extra[1]["popup"]["width"], 310);
    let explicit = f.load("islands: [{id: time, widgets: [clock, calendar]}]");
    assert_eq!(explicit["auxiliary"], json!([]));
    assert_eq!(explicit["widgets"][0]["source"], "clock");
    assert_eq!(explicit["widgets"][0]["interactions"]["right"], "action");
    assert_eq!(explicit["islands"].as_array().unwrap().len(), 2);
    let custom = f.load("islands: []\nbar: {clock: {interactions: {right: none}}}");
    assert_eq!(custom["auxiliary"][0]["interactions"]["right"], "none");
}

#[test]
fn bad_time_settings_and_missing_popup_targets_fail_validation() {
    let f = Fixture::new();
    f.write("widgets/plain.yaml", "icon: P\naction: [echo]");
    for (option, reason) in [
        ("calendar: {week_start: tuesday}", "week_start"),
        ("timer: {format: dd}", "timer.format"),
        ("world-clock: {cities: [Not/AZone]}", "cities"),
        ("timer: {interactions: {middle: 'popup:plain'}}", "no popup"),
        (
            "timer: {interactions: {left: 'popup:missing'}}",
            "no definition",
        ),
    ] {
        f.invalid(
            &format!(
                "islands: [{{widgets: [calendar, timer, world-clock]}}]\nwidgets:\n  {option}"
            ),
            reason,
        );
    }
    f.invalid("islands: []\nbar: {clock: {format: 5}}", "bar.clock.format");
}

#[test]
fn deferred_popup_checks_point_to_the_referencing_gesture() {
    let f = Fixture::new();
    f.write("widgets/plain.yaml", "icon: P\naction: [echo]");
    for (widget, target, reason) in [
        ("widgets:\n  audio:", "absent", "no definition"),
        ("bar:\n  clock:", "plain", "no popup"),
    ] {
        f.write(
            "links.yaml",
            &format!("{widget}\n    interactions:\n      middle: 'popup:{target}'"),
        );
        let result = f.invalid(
            "imports: [links.yaml]\nislands: [{widgets: [audio]}]\nbar: {clock: {interactions: {right: none}}}\nwidgets: {audio: {interactions: {left: none}}}",
            reason,
        );
        let error = result["error"].as_str().unwrap();
        assert!(
            error.contains("links.yaml: line 4:") && error.contains(".interactions.middle"),
            "{error}"
        );
    }
}

#[test]
fn schemas_distinguish_definitions_overrides_and_shared_styles() {
    let schema = |kind| {
        let output = Command::new(env!("CARGO_BIN_EXE_pleat"))
            .args(["schema", kind])
            .output()
            .unwrap();
        assert!(output.status.success());
        serde_json::from_slice::<Value>(&output.stdout).unwrap()
    };
    let layout = schema("layout");
    let widget = schema("widget");
    let root = &layout["properties"];
    let overrides = &root["widgets"]["additionalProperties"];
    assert_eq!(
        layout["anyOf"],
        json!([
            {"required":["islands"]},
            {"required":["imports"]},
            {"required":["profiles"],"properties":{"profiles":{"minProperties":1}}}
        ])
    );
    assert_eq!(
        layout["definitions"]["island"]["required"],
        json!(["widgets"])
    );
    let fragment = schema("fragment");
    assert!(fragment.get("anyOf").is_none());
    for (key, field) in root.as_object().unwrap() {
        if matches!(key.as_str(), "profiles" | "machines") {
            assert!(fragment["properties"].get(key).is_none());
        } else if key == "widgets" {
            // A fragment can supply one coordinate and inherit the other.
            let mut partial = field.clone();
            let location = &mut partial["additionalProperties"]["properties"]["location"];
            assert_eq!(
                location.as_object_mut().unwrap().remove("required"),
                Some(json!(["latitude", "longitude"]))
            );
            assert_eq!(fragment["properties"][key], partial);
        } else if key != "islands" {
            assert_eq!(&fragment["properties"][key], field);
        }
    }
    assert_eq!(widget["additionalProperties"], false);
    assert_eq!(overrides["additionalProperties"], false);
    assert!(
        widget["properties"]["source"]["enum"]
            .as_array()
            .unwrap()
            .contains(&json!("night-light"))
    );
    let mut expected = widget["properties"].clone();
    expected.as_object_mut().unwrap().remove("source");
    assert_eq!(
        expected
            .as_object_mut()
            .unwrap()
            .remove("metadata")
            .unwrap()["required"],
        json!(["name"])
    );
    let mut instance = overrides["properties"].clone();
    assert!(instance.as_object_mut().unwrap().remove("use").is_some());
    let values = instance
        .as_object_mut()
        .unwrap()
        .remove("settings")
        .unwrap();
    let specs = expected
        .as_object_mut()
        .unwrap()
        .remove("settings")
        .unwrap();
    assert_ne!(values, specs);
    assert_eq!(instance, expected);
    let popup = &expected["popup"]["properties"];
    assert_eq!(popup["qml"]["type"], "string");
    assert_eq!(popup["width"]["minimum"], 240);
    let shared = &root["defaults"]["properties"]["popup"]["properties"];
    assert!(shared.get("qml").is_none());
    assert_eq!(shared["width"], popup["width"]);
    assert_eq!(root["bar"]["properties"]["height"]["maximum"], 64);
    assert_eq!(popup["height"]["maximum"], 900);
    let f = Fixture::new();
    f.invalid(
        "islands: [{widgets: [network]}]\nwidgets: {network: {source: audio}}",
        "unknown option 'source'",
    );
    f.invalid("islands: []\ndefaults: {popup: {width: 239}}", "240–800");
}

#[test]
fn validation_points_to_the_file_and_line_that_supplied_the_field() {
    let f = Fixture::new();
    for (yaml, message) in [
        ("islands: []\nwrong: true", "line 2: unknown option 'wrong'"),
        (
            "islands:\n  - widgets: [audio]\n  - widgets: [network]\n    gap: 60",
            "line 4: islands[1].gap",
        ),
        (
            "islands: []\nstyles:\n  small:\n    states:\n      hover: {oops: true}",
            "line 5: styles.small.states.hover: unknown option 'oops'",
        ),
        (
            "islands: [{widgets: [audio]}]\nwidgets:\n  audio:\n    popup:\n      width: 10",
            "line 5: widgets.audio.popup.width",
        ),
        (
            "islands: []\ndefaults:\n  rules:\n    - when: {active: true}\n      set: {opacity: 2}",
            "line 5: defaults.rules[0].set.opacity",
        ),
    ] {
        f.invalid(yaml, &format!("pleat.yaml: {message}"));
    }
    f.write(
        "widgets/reading.yaml",
        "icon: R\naction: [reader]\npopup:\n  width: 42",
    );
    let message = "reading.yaml: line 4: reading.popup.width";
    f.invalid(
        "islands: [{widgets: [reading]}]\nwidgets: {reading: {label: Custom}}",
        message,
    );
    f.load("islands: []");
    let listing = f.run("widgets");
    let reading = listing
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == "reading")
        .unwrap();
    assert!(reading["error"].as_str().unwrap().contains(message));
    f.write(
        "widgets/reading.yaml",
        "icon: R\naction: [reader]\npopup: {width: 320}",
    );
    f.load("islands: [{widgets: [reading]}]");
}

#[test]
fn yaml_nesting_is_bounded_before_collecting_child_locations() {
    let f = Fixture::new();
    f.invalid(
        &(0..140)
            .map(|i| format!("{}level:\n", " ".repeat(i)))
            .collect::<String>(),
        "nesting",
    );
}

#[test]
fn imports_overlay_mappings_replace_lists_and_keep_style_precedence() {
    let f = Fixture::new();
    let shared = f.write(
        "parts/base.yaml",
        r#"
styles: {quiet: {size: 14, popup: {radius: 17, duration: 210}}}
defaults: {style: quiet}
widgets:
  audio: {size: 19, popup: {width: 300}}
islands: [{widgets: [battery]}]
"#,
    );
    let local = f.write(
        "parts/local.yaml",
        "imports: [base.yaml]\nstyles: {quiet: {size: 15}}",
    );
    f.write(
        "next.yaml",
        "styles: {quiet: {size: 17}}\nwidgets: {audio: {popup: {height: 360}}}",
    );
    let result = f.snapshot(
        r#"
widgets: {audio: {popup: {width: 280}}}
islands: [{widgets: [network, audio], defaults: {size: 18}}, {widgets: [battery]}]
imports: [parts/local.yaml, next.yaml]
"#,
    );
    watched(&result, &shared);
    watched(&result, &local);
    let widgets = &result["config"]["widgets"];
    assert_eq!(widgets[0]["size"], 18, "{result}");
    assert_eq!(widgets[1]["size"], 19);
    assert_eq!(
        widgets[1]["popup"],
        json!({"radius":17,"width":280,"height":360,"duration":210})
    );
    assert_eq!(widgets[2]["size"], 17);
    assert_eq!(f.run("widgets")[1]["settings"], widgets[1]);
    assert_eq!(
        f.load("imports: [parts/base.yaml]")["widgets"][0]["id"],
        "battery"
    );
}

#[test]
fn imported_assets_keep_their_own_origins_through_partial_overrides() {
    let f = Fixture::new();
    f.write("widgets/tally.yaml", "icon: T");
    f.write(
        "a/assets.yaml",
        "widgets: {tally: {icon: one.svg, activity: {qml: Count.qml}}}",
    );
    f.write(
        "b/assets.yaml",
        "widgets: {tally: {active_icon: two.svg, popup: {qml: Panel.qml}}}",
    );
    let icon = f.write("a/one.svg", "");
    let active = f.write("b/two.svg", "");
    let count = f.write("a/Count.qml", "");
    let popup = f.write("b/Panel.qml", "");
    let result=f.snapshot("imports: [a/assets.yaml, b/assets.yaml]\nislands: [{widgets: [tally]}]\nwidgets: {tally: {activity: {shortcut: Add}, popup: {width: 320}}}");
    let widget = &result["config"]["widgets"][0];
    assert_eq!(widget["id"], "tally", "{result}");
    for (url, asset) in [
        (&widget["icons"]["icon"][0], icon),
        (&widget["icons"]["active_icon"][0], active),
        (&widget["activity"]["qml"], count),
        (&widget["popup"]["qml"], popup),
    ] {
        watched(&result, &asset);
        assert_eq!(image_path(url), pleat::file_url(&asset));
    }
    assert_eq!(f.run("widgets")[0]["settings"], *widget);
}

#[test]
fn imports_report_cycles_missing_paths_and_the_source_of_bad_settings() {
    let f = Fixture::new();
    let root = "imports: [parts/shared.yaml]\nislands: [{widgets: [audio]}]";
    let missing = f.invalid(root, "shared.yaml");
    watched(&missing, &f.path("parts"));
    f.write("parts/shared.yaml", "imports: [nested.yaml]");
    let nested = f.invalid(root, "nested.yaml");
    watched(&nested, &f.path("parts/nested.yaml"));
    f.write("parts/nested.yaml", "imports: [link.yaml]");
    symlink("../pleat.yaml", f.path("parts/link.yaml")).unwrap();
    let cycle = f.invalid(root, "import cycle");
    assert!(
        cycle["error"]
            .as_str()
            .unwrap()
            .contains("shared.yaml: line 1")
    );
    watched(&cycle, &f.path("parts"));
    f.write(
        "parts/nested.yaml",
        "widgets:\n  audio:\n    popup:\n      width: 12",
    );
    f.invalid(
        &format!("{root}\nwidgets: {{audio: {{popup: {{height: 180}}}}}}"),
        "nested.yaml: line 4: widgets.audio.popup.width",
    );
    f.write("parts/nested.yaml", "bar:\n  typo: 1");
    f.invalid(root, "nested.yaml: line 2: bar: unknown option");
    f.write("parts/nested.yaml", "bar: {gap: 10}");
    assert_eq!(f.load(root)["bar"]["gap"], 10);
    for invalid in [
        "other.yaml",
        "[null]",
        "[1]",
        "['']",
        "[https://example.org/a.yaml]",
    ] {
        f.invalid(&format!("imports: {invalid}\nislands: []"), "imports");
    }
}

#[test]
fn list_edits_address_named_islands_and_preserve_unedited_fields() {
    let f = Fixture::new();
    f.write(
        "base.yaml",
        r#"
defaults: {size: 14}
widgets: {audio: {size: 21, popup: {radius: 6}}}
islands:
  - {id: older, widgets: [timer]}
  - id: now
    position: center
    widgets: [bar.clock]
    dynamic:
      activities: {left: [media], right: [timer]}
      feedback: [audio]
  - id: system
    widgets: [network, audio, battery]
    gap: 12
    defaults: {size: 17}
"#,
    );
    let result = f.load(
        r#"
imports: [base.yaml]
reset: [widgets.audio.size, islands.system.gap]
islands:
  remove: [older]
  insert:
    - before: system
      items: [{id: extra, widgets: [calendar]}]
  append: [{id: tools, widgets: [clock]}]
  update:
    system:
      widgets:
        append: [brightness]
        insert:
          - {before: audio, items: [bluetooth]}
          - {after: audio, items: [night-light]}
        remove: [battery]
    now:
      dynamic:
        activities: {right: {append: [stopwatch]}}
        feedback: {append: [brightness]}
"#,
    );
    let groups = result["islands"].as_array().unwrap();
    assert_eq!(
        groups
            .iter()
            .map(|v| v["id"].as_str().unwrap())
            .collect::<Vec<_>>(),
        ["bar.workspaces", "now", "extra", "system", "tools"]
    );
    assert_eq!(
        groups[3]["widgets"],
        json!(["network", "bluetooth", "audio", "night-light", "brightness"])
    );
    assert!(groups[3]["style"].get("gap").is_none());
    assert_eq!(
        groups[1]["dynamic"]["activities"],
        json!({"left":["media"],"right":["timer","stopwatch"]})
    );
    assert_eq!(
        groups[1]["dynamic"]["feedback"],
        json!(["audio", "brightness"])
    );
    let audio = &result["widgets"][3];
    assert_eq!(audio["id"], "audio");
    assert_eq!(audio["size"], 17);
    assert_eq!(audio["popup"]["radius"], 6);
    assert_eq!(f.run("widgets")[3]["settings"], *audio);
}

#[test]
fn edits_in_imported_fragments_are_applied_in_order_and_revalidated() {
    let f = Fixture::new();
    f.invalid("reset: [defaults.size]", "no inherited setting");
    f.invalid("islands: {remove: [now]}", "need an inherited list");
    f.write(
        "base.yaml",
        r#"
islands:
  - id: now
    position: center
    widgets: [bar.clock]
    dynamic: {activities: [media]}
  - {id: system, widgets: [audio]}
"#,
    );
    f.write(
        "extra.yaml",
        r#"
islands:
  update:
    now: {dynamic: {activities: {append: [timer]}}}
    system: {widgets: {append: [network]}}
"#,
    );
    let result = f.load(
        r#"
imports: [base.yaml, extra.yaml]
islands:
  update:
    system:
      widgets:
        insert: [{before: network, items: [brightness]}]
"#,
    );
    assert_eq!(
        result["islands"][1]["dynamic"]["activities"],
        json!(["media", "timer"])
    );
    assert_eq!(
        result["islands"][2]["widgets"],
        json!(["audio", "brightness", "network"])
    );
    for (edits, message) in [
        ("reset: [widgets.a]", "cannot reset"),
        (
            "islands: {update: {unknown: {gap: 1}}}",
            "no item named 'unknown'",
        ),
        ("islands: {update: {system: {id: bar}}}", "cannot rename"),
        ("islands: {update: {system: {gap: 100}}}", "gap"),
        (
            "islands: {update: {system: {widgets: {append: [audio]}}}}",
            "duplicate widget",
        ),
        (
            "islands: {update: {system: {widgets: {remove: [audio]}}}}",
            "nonempty",
        ),
        (
            "islands: {update: {system: {widgets: {remove: [missing]}}}}",
            "no item named 'missing'",
        ),
        (
            "islands: {update: {system: {widgets: {insert: [{before: audio, after: audio, items: [timer]}]}}}}",
            "exactly one",
        ),
        (
            "islands: {update: {system: {widgets: {add: [timer]}}}}",
            "unknown option",
        ),
        (
            "islands: {append: [{widgets: [timer], bad: true}]}",
            "unknown option 'bad'",
        ),
    ] {
        f.invalid(&format!("imports: [base.yaml]\n{edits}"), message);
    }
}

#[test]
fn profiles_select_one_final_layer_and_only_watch_its_dependencies() {
    let f = Fixture::new();
    let host = fs::read_to_string("/proc/sys/kernel/hostname").unwrap();
    let laptop = f.write(
        "profiles/laptop.yaml",
        "imports: [shared.yaml]\nwidgets: {audio: {size: 21}}",
    );
    let shared = f.write(
        "profiles/shared.yaml",
        "islands: {update: {system: {widgets: {append: [battery]}}}}",
    );
    let quiet = f.write("profiles/quiet.yaml", "islands: [{widgets: [clock]}]");
    let layout = format!(
        r#"
profiles:
  laptop: profiles/laptop.yaml
  quiet: profiles/quiet.yaml
  offline: unavailable.yaml
machines:
  "{}": laptop
islands: [{{id: system, widgets: [audio]}}]
widgets: {{audio: {{size: 18}}}}
"#,
        host.trim()
    );
    let result = f.snapshot(&layout);
    assert_eq!(result["config"]["profile"], "laptop", "{result}");
    assert_eq!(result["config"]["widgets"][0]["size"], 21);
    assert_eq!(result["config"]["widgets"][1]["id"], "battery");
    let watch = result["watch"].as_array().unwrap();
    assert!(watch.contains(&json!(laptop)) && watch.contains(&json!(shared)));
    assert!(!watch.contains(&json!(quiet)));
    let overridden = f.with_profile("check", Some("quiet"));
    assert_eq!(overridden["config"]["widgets"][0]["id"], "clock");
    assert!(
        !overridden["watch"]
            .as_array()
            .unwrap()
            .contains(&json!(laptop))
    );
    assert_eq!(f.with_profile("widgets", Some("quiet"))[0]["id"], "clock");
    let base = f.with_profile("check", Some("base"));
    assert_eq!(base["config"]["widgets"][0]["size"], 18);
    assert_eq!(base["config"]["widgets"].as_array().unwrap().len(), 1);
    assert_eq!(
        f.snapshot(&layout.replace(
            &format!(r#""{}": laptop"#, host.trim()),
            &format!(r#""{}-other": laptop"#, host.trim())
        ))["config"],
        base["config"]
    );
    let missing = f.with_profile("check", Some("offline"));
    assert!(
        missing["watch"]
            .as_array()
            .unwrap()
            .contains(&json!(f.path("unavailable.yaml")))
    );
    assert!(
        missing["error"]
            .as_str()
            .unwrap()
            .contains("profile 'offline'")
    );
    assert!(
        f.with_profile("check", Some("typo"))["error"]
            .as_str()
            .unwrap()
            .contains("unknown profile")
    );
}

#[test]
fn profile_selection_is_limited_to_the_entry_layout() {
    let f = Fixture::new();
    for (field, error) in [
        ("profiles: {base: base.yaml}", "reserved"),
        ("profiles: {bad: 'https://example.com'}", "local file"),
        ("machines: {pc: typo}", "declared profile"),
        ("profiles: [laptop]", "mapping"),
    ] {
        f.invalid(&format!("islands: []\n{field}"), error);
    }
    f.write("part.yaml", "profiles: {extra: extra.yaml}");
    f.invalid(
        "imports: [part.yaml]\nislands: []",
        "unknown option 'profiles'",
    );
    f.write("pleat.yaml", "islands: []\nprofiles: {loop: pleat.yaml}");
    assert!(
        f.with_profile("check", Some("loop"))["error"]
            .as_str()
            .unwrap()
            .contains("import cycle")
    );
}

#[test]
fn imported_style_errors_keep_the_field_location_after_sibling_overrides() {
    let f = Fixture::new();
    let root = "imports: [base.yaml]\nislands: [{widgets: [audio]}]";
    f.write("base.yaml", "bar:\n  background: missing-ink");
    f.invalid(
        &format!("{root}\nbar: {{gap: 10}}"),
        "base.yaml: line 2: bar.background: unknown color",
    );
    f.write(
        "base.yaml",
        "bar:\n  background:\n    - ink\n    - missing-ink",
    );
    f.invalid(
        &format!("{root}\nbar: {{gap: 10}}"),
        "base.yaml: line 4: bar.background[1]: unknown color",
    );
    f.write("base.yaml", "widgets:\n  audio:\n    color: missing-ink");
    f.invalid(
        &format!("{root}\nwidgets: {{audio: {{size: 16}}}}"),
        "base.yaml: line 3: widgets.audio.color: unknown color",
    );
}

#[test]
fn imported_values_keep_their_location_when_siblings_change() {
    let f = Fixture::new();
    for (base, sibling, expected) in [
        (
            "bar:\n  workspaces:\n    labels:\n      1: ''",
            "bar: {workspaces: {labels: {2: Code}}}",
            "line 4: bar.workspaces.labels.1",
        ),
        (
            "theme:\n  accent: bad",
            "theme: {source: custom}",
            "line 2: theme.accent",
        ),
        (
            "theme:\n  palette:\n    peach: bad",
            "theme: {palette: {lime: '#00ff00'}}",
            "line 3: theme.palette.peach",
        ),
        (
            "widgets:\n  audio:\n    interactions:\n      left: adjust",
            "widgets: {audio: {interactions: {right: none}}}",
            "line 4: widgets.audio.interactions.left",
        ),
        (
            "bar:\n  clock:\n    interactions:\n      left: adjust",
            "bar: {clock: {interactions: {right: none}}}",
            "line 4: bar.clock.interactions.left",
        ),
        (
            "widgets:\n  audio:\n    format: bad",
            "widgets: {audio: {size: 16}}",
            "line 3: widgets.audio.format",
        ),
    ] {
        f.write("base.yaml", base);
        let layout = format!("imports: [base.yaml]\nislands: [{{widgets: [audio]}}]\n{sibling}");
        let result = f.invalid(&layout, &format!("base.yaml: {expected}"));
        assert!(
            !result["error"].as_str().unwrap().contains("pleat.yaml"),
            "{result}"
        );
    }
}

#[test]
fn invalid_inherited_binding_points_to_the_widget_definition() {
    let f = Fixture::new();
    f.write(
        "widgets/audio.yaml",
        "source: audio\ninteractions:\n  left: adjust",
    );
    f.invalid(
        "islands: [{widgets: [audio]}]\nwidgets: {audio: {interactions: {right: none}}}",
        "widgets/audio.yaml: line 3: audio.interactions.left",
    );
}

#[test]
fn reset_disambiguates_dotted_island_ids() {
    let f = Fixture::new();
    let dotted = "  - {id: system.defaults, gap: 12, widgets: [network]}";
    f.write(
        "base.yaml",
        &format!("islands:\n  - {{id: system, defaults: {{gap: 19}}, widgets: [audio]}}\n{dotted}"),
    );
    let plain = "imports: [base.yaml]\nreset: [islands.system.defaults.gap]";
    f.invalid(plain, "ambiguous island");
    let result = f.load(
        r#"imports: [base.yaml]
reset: ['islands."system.defaults".gap']"#,
    );
    assert_eq!(result["widgets"][0]["gap"], 19);
    assert!(result["islands"][3]["style"].get("gap").is_none());
    let result = f.load(
        r#"imports: [base.yaml]
reset: ['islands."system".defaults.gap']"#,
    );
    assert_ne!(result["widgets"][0]["gap"], 19);
    assert_eq!(result["islands"][3]["style"]["gap"], 12);
    f.write("base.yaml", &format!("islands:\n{dotted}"));
    assert!(f.load(plain)["islands"][2]["style"].get("gap").is_none());
}

#[test]
fn reset_selects_literal_mapping_keys_without_confusing_them_with_paths() {
    let f = Fixture::new();
    f.write(
        "base.yaml",
        r#"
styles:
  system: {popup: {color: red}}
  system.popup: {color: blue}
bar: {workspaces: {labels: {1: Code, 2: Chat}}}
widgets:
  audio: {style: system}
  network: {style: system.popup}
islands: [{widgets: [audio, network]}]
"#,
    );
    f.write("extra.yaml", "imports: [base.yaml]\nbar: {gap: 8}");
    let layout =
        |path: &str| format!("imports: [extra.yaml]\nreset: ['{path}', bar.workspaces.labels.1]");
    f.invalid(&layout("styles.system.popup.color"), "ambiguous");
    let result = f.load(&layout(r#"styles."system.popup".color"#));
    assert!(result["widgets"][0]["popup"]["color"].is_string());
    assert!(result["widgets"][1].get("color").is_none());
    assert_eq!(result["bar"]["workspaces"]["labels"], json!({"2":"Chat"}));
    let result = f.load(&layout(r#"styles."system".popup.color"#));
    assert!(result["widgets"][0]["popup"].get("color").is_none());
    assert!(result["widgets"][1]["color"].is_string());
}

#[test]
fn reset_parses_escaped_names_and_rejects_malformed_selectors() {
    let f = Fixture::new();
    f.write(
        "base.yaml",
        r#"
styles:
  'a."b\c': {size: 21}
widgets:
  audio: {style: 'a."b\c'}
islands:
  - {id: 'a."b\c', widgets: [audio], gap: 7}
"#,
    );
    let layout = |key: &str| {
        format!("imports: [base.yaml]\nreset: ['styles.{key}.size', 'islands.{key}.gap']")
    };
    let result = f.load(&layout(r#""a.\"b\\c""#));
    assert!(result["widgets"][0].get("size").is_none());
    assert!(result["islands"][2]["style"].get("gap").is_none());
    for key in [r#""a"#, r#""a"x"#, r#""a\z""#, "", "a."] {
        f.invalid(&layout(key), "cannot reset");
    }
    f.invalid(
        "imports: [base.yaml]\nreset: [islands.0.gap]",
        "cannot reset",
    );
}

#[test]
fn moving_an_island_preserves_field_origins_through_updates_and_resets() {
    let f = Fixture::new();
    f.write("base.yaml", "islands: [{id: original, widgets: [timer]}]");
    f.write("parts/add.yaml", "islands:\n  append:\n    - id: system\n      widgets: [audio]\n      background: missing-ink");
    f.write(
        "move.yaml",
        r#"
islands:
  remove: [original]
  insert:
    - before: system
      items: [{widgets: [network]}, {widgets: [battery]}]
  update:
    system: {gap: 11}
"#,
    );
    let imports = "imports: [base.yaml, parts/add.yaml, move.yaml]";
    f.invalid(imports, "add.yaml: line 5: islands[2].background");
    let config = f.load(&format!("{imports}\nreset: [islands.system.background]"));
    assert_eq!(config["islands"][4]["style"]["gap"], 11);
}

#[test]
fn missing_widget_fields_keep_their_declaration_after_other_overrides() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [test]}]";
    f.write("widgets/test.yaml", "icon: T");
    for extra in [
        "",
        "\ndefaults: {size: 15}",
        "\nwidgets: {test: {label: Test}}",
    ] {
        f.invalid(
            &format!("{layout}{extra}"),
            "widgets/test.yaml: line 1: test.action",
        );
    }
    f.write(
        "widgets/test.yaml",
        r#"icon: T
status: [read]
action: [toggle]
slider:
  field: level
  min: 0
  set: [set-level, "{value}"]"#,
    );
    let override_label = "widgets: {test: {slider: {label: Level}}}";
    for extra in ["", override_label] {
        f.invalid(
            &format!("{layout}\n{extra}"),
            "widgets/test.yaml: line 4: test.slider.max",
        );
    }
    f.write("max.yaml", "widgets:\n  test:\n    slider:\n      max: -1");
    f.invalid(
        &format!("imports: [max.yaml]\n{layout}\n{override_label}"),
        "max.yaml: line 4: widgets.test.slider.max",
    );
}

#[test]
fn dynamic_diagnostics_identify_the_declaration_and_invalid_placement() {
    let f = Fixture::new();
    f.write(
        "clock.yaml",
        "islands:\n  - id: now\n    widgets: [bar.clock]\n    dynamic: {activities: [timer]}",
    );
    let update = "islands: {update: {now: {dynamic: {feedback_ms: 500}}}}";
    let declaration = "clock.yaml: line 4: islands[0].dynamic requires a center island";
    f.invalid(&format!("imports: [clock.yaml]\n{update}"), declaration);
    f.write(
        "move.yaml",
        "islands:\n  update:\n    now:\n      position: left\n      widgets: [audio]",
    );
    let result = f.invalid(
        &format!("imports: [clock.yaml, move.yaml]\n{update}"),
        declaration,
    );
    let error = result["error"].as_str().unwrap();
    assert!(
        error.contains("move.yaml: line 4: islands[0].position"),
        "{error}"
    );
    assert!(
        error.contains("move.yaml: line 5: islands[0].widgets"),
        "{error}"
    );
    assert!(!error.contains("pleat.yaml"), "{error}");

    // Resetting a whole mapping lets a later declaration take its place.
    f.write(
        "new.yaml",
        &format!("reset: [islands.now.dynamic]\n{update}"),
    );
    f.invalid(
        "imports: [clock.yaml, new.yaml]\nislands: {update: {now: {dynamic: {mode: compact}}}}",
        "new.yaml: line 2: islands[0].dynamic.activities is required",
    );
}

#[test]
fn slider_errors_identify_the_range_and_step_across_layers() {
    let f = Fixture::new();
    f.write(
        "widgets/night-light.yaml",
        r#"source: night-light
icon: N
status: [read]
action: [toggle]
slider:
  field: temperature
  min: 2500
  max: 5500
  step: 100
  set: [set-temperature, "{value}"]
"#,
    );
    f.write(
        "range.yaml",
        "widgets:\n  night-light:\n    slider:\n      min: 2600",
    );
    f.write(
        "steps.yaml",
        "widgets:\n  night-light:\n    slider:\n      step: 77",
    );
    let root = "imports: [range.yaml, steps.yaml]\nislands: [{widgets: [night-light]}]\nwidgets: {night-light: {slider: {label: Warmth}}}";
    let output = f.invalid(root, "steps.yaml: line 4: widgets.night-light.slider.step");
    let error = output["error"].as_str().unwrap();
    assert!(
        error.contains("range.yaml: line 4: widgets.night-light.slider.min"),
        "{error}"
    );
    assert!(
        error.contains("night-light.yaml: line 8: night-light.slider.max"),
        "{error}"
    );
    assert!(!error.contains("pleat.yaml"), "{error}");
}

#[test]
fn dynamic_errors_follow_imported_settings_after_reordering() {
    let f = Fixture::new();
    let root =
        "imports: [part.yaml]\nislands: {insert: [{before: now, items: [{widgets: [audio]}]}]}";
    let part =
        "islands:\n  - id: now\n    widgets: [bar.clock]\n    dynamic:\n      activities: [timer]";
    f.write("part.yaml", part);
    f.invalid(
        root,
        "part.yaml: line 4: islands[1].dynamic requires a center island",
    );
    let center = format!("{part}\n    position: center");
    f.write("part.yaml", &center.replace("timer", "audio"));
    f.invalid(root, "part.yaml: line 5: islands[1].dynamic.activities[0]");
    f.write(
        "part.yaml",
        &center.replace("[timer]", "{left: [timer], right: [timer]}"),
    );
    f.invalid(
        root,
        "part.yaml: line 5: islands[1].dynamic.activities.right[0]",
    );
    f.write(
        "part.yaml",
        &center.replace("timer]", "timer]\n      feedback: [battery]"),
    );
    f.invalid(root, "part.yaml: line 6: islands[1].dynamic.feedback[0]");
}

#[test]
fn invalid_supplied_fields_cannot_be_hidden_by_an_override() {
    let f = Fixture::new();
    for (fragment, replacement, message) in [
        ("bar: {gap: false}", "bar: {gap: 8}", "bar.gap"),
        (
            "bar: {background: [ink]}",
            "bar: {background: red}",
            "bar.background",
        ),
        (
            "widgets: {audio: {size: false}}",
            "widgets: {audio: {size: 16}}",
            "widgets.audio.size",
        ),
        (
            "widgets: {audio: {size: 99}}",
            "widgets: {audio: {size: 16}}",
            "widgets.audio.size",
        ),
        (
            "widgets: {audio: {popup: {typo: 1}}}",
            "reset: [widgets.audio.popup]",
            "unknown option 'typo'",
        ),
        (
            "widgets: {unplaced: {size: false}}",
            "",
            "widgets.unplaced.size",
        ),
        (
            "defaults: {rules: [{set: {color: blue}}]}",
            "defaults: {rules: []}",
            "rules[0].when",
        ),
        (
            "defaults: {rules: [{when: {n: {lt: false}}, set: {color: blue}}]}",
            "defaults: {rules: []}",
            "rules[0].when.n.lt",
        ),
    ] {
        f.write("part.yaml", fragment);
        let output = f.invalid(
            &format!("imports: [part.yaml]\nislands: [{{widgets: [audio]}}]\n{replacement}"),
            message,
        );
        assert!(
            output["error"]
                .as_str()
                .unwrap()
                .contains("part.yaml: line 1"),
            "{output}"
        );
    }
    f.write("part.yaml", "widgets: {audio: {color: later, format: bad}}");
    f.load("imports: [part.yaml]\nislands: [{widgets: [audio]}]\ntheme: {palette: {later: '#112233'}}\nreset: [widgets.audio.format]");
}

#[test]
fn list_edits_can_leave_membership_incomplete_between_imports() {
    let f = Fixture::new();
    f.write("base.yaml", "islands: [{id: system, widgets: [audio]}]");
    f.write(
        "remove.yaml",
        "islands: {update: {system: {widgets: {remove: [audio]}}}}",
    );
    let imports = "imports: [base.yaml, remove.yaml]";
    f.invalid(
        imports,
        "remove.yaml: line 1: islands[0].widgets needs a nonempty list",
    );
    let refill = "islands: {update: {system: {widgets: {append: [network]}}}}";
    let config = f.load(&format!("{imports}\n{refill}"));
    assert_eq!(config["islands"][2]["widgets"], json!(["network"]));

    // A subsequent replacement can also resolve a duplicate introduced by an edit.
    f.write(
        "remove.yaml",
        "islands: {update: {system: {widgets: {append: [audio]}}}}",
    );
    f.invalid(imports, "duplicate widget");
    f.load(&format!("{imports}\nislands: [{{widgets: [network]}}]"));
}

#[test]
fn activity_edits_can_move_the_last_member_between_sides_across_files() {
    let f = Fixture::new();
    f.write(
        "clock.yaml",
        r#"
islands:
  - id: now
    position: center
    widgets: [bar.clock]
    dynamic: {activities: {left: [timer], right: []}}
"#,
    );
    let imports = "imports: [clock.yaml, clear.yaml]";
    let edit = "islands:\n  update:\n    now:\n      dynamic:\n        activities:";
    for clear in ["{remove: [timer]}", "[]"] {
        f.write("clear.yaml", &format!("{edit}\n          left: {clear}"));
        let result = f.invalid(imports, "dynamic.activities needs a nonempty list");
        assert!(
            result["error"]
                .as_str()
                .unwrap()
                .contains("clear.yaml: line 6: islands[0].dynamic.activities.left"),
            "{result}"
        );
        let config = f.load(&format!(
            "{imports}\n{edit}\n          right: {{append: [timer]}}"
        ));
        assert_eq!(
            config["islands"][1]["dynamic"]["activities"],
            json!({"left": [], "right": ["timer"]})
        );
    }
}

#[test]
fn later_replacement_cannot_hide_invalid_island_edit_operands() {
    let f = Fixture::new();
    f.write("base.yaml", "islands: [{id: system, widgets: [audio]}]");
    for (patch, error) in [
        ("widgets: []", "nonempty list"),
        ("widgets: [audio, audio]", "duplicate widget"),
        ("widgets: {append: [false]}", "widget IDs"),
        (
            "widgets: {insert: [{after: audio, items: [' ']}]}",
            "widget IDs",
        ),
        ("gap: 99", "gap"),
        ("dynamic: {activities: []}", "nonempty list"),
        ("dynamic: {activities: {left: [false]}}", "widget IDs"),
        ("dynamic: {feedback_ms: -1}", "feedback_ms"),
        ("defaults: {size: false}", "size"),
    ] {
        f.write(
            "bad.yaml",
            &format!("islands:\n  update:\n    system: {{{patch}}}"),
        );
        let result = f.invalid(
            "imports: [base.yaml, bad.yaml]\nislands: [{widgets: [network]}]",
            error,
        );
        assert!(
            result["error"]
                .as_str()
                .unwrap()
                .contains("bad.yaml: line 3"),
            "{result}"
        );
    }
}

#[test]
fn required_fields_are_checked_after_resets_and_partial_updates() {
    let f = Fixture::new();
    f.write("part.yaml", "islands: [{id: system, widgets: [audio]}]");
    let reset = "imports: [part.yaml]\nreset: [islands.system.widgets]";
    f.invalid(reset, "islands[0].widgets");
    let result = f.load(&format!(
        "{reset}\nislands: {{update: {{system: {{widgets: [network]}}}}}}"
    ));
    assert_eq!(result["widgets"][0]["id"], "network");
    f.invalid("imports: [part.yaml]\nislands: {append: [{id: extra, gap: false, widgets: [timer]}], update: {extra: {gap: 8}}}", "gap");
}

#[test]
fn package_catalogue_reports_metadata_without_running_the_package() {
    let f = Fixture::new();
    let marker = f.path("ran");
    let manifest = f.write(
        "widgets/read/widget.yaml",
        &format!(
            r#"
metadata:
  name: Reader
  description: Open my reading list.
  version: "1.2"
  author: A. Reader
  license: MIT
  homepage: https://example.com
icon: R
status: [touch, "{}"]
action: [echo]
"#,
            marker.display()
        ),
    );
    f.write("widgets/assets/data.yaml", "not a definition");
    f.write("widgets/unused/widget.yaml", "metadata: {name: false}");
    let config =
        f.load("islands: [{widgets: [books]}]\nwidgets: {books: {use: read}, spare: {use: read}}");
    let instance = &config["widgets"][0];
    assert_eq!(instance["id"], "books");
    assert!(instance.get("use").is_none() && instance.get("metadata").is_none());
    let rows = f.run("widgets");
    let rows = rows.as_array().unwrap();
    let entry = |id: &str| rows.iter().find(|row| row["id"] == id).unwrap();
    assert_eq!(rows[0]["settings"], *instance);
    for id in ["books", "spare", "read"] {
        let row = entry(id);
        assert_eq!(row["definition_id"], "read");
        assert_eq!(row["path"], json!(manifest));
        assert_eq!(row["metadata"]["name"], "Reader");
        assert_eq!(row["metadata"]["version"], "1.2");
        assert_eq!(row["placed"], id == "books");
    }
    assert!(
        entry("unused")["error"]
            .as_str()
            .unwrap()
            .contains("metadata.name")
    );
    assert!(rows.iter().all(|row| row["id"] != "assets"));
    assert!(!marker.exists());
}

#[test]
fn package_assets_follow_their_definition_and_overrides_follow_their_own_files() {
    let f = Fixture::new();
    let manifest = f.write(
        "widgets/display/widget.yaml",
        r#"
icon: ./light.svg
settings: {operation: {type: string, default: toggle}}
status: [./helper, status]
action: [./helper, "{settings.operation}"]
slider: {field: power, min: 0, max: 100, set: [./helper, power, "{value}"]}
selection: {field: mode, options: {eco: Eco, normal: Normal}, set: [./helper, mode, "{value}"]}
popup: {qml: Panel.qml}
"#,
    );
    let icon = f.write("widgets/display/light.svg", "<svg/>");
    let panel = f.write("widgets/display/Panel.qml", "Item {}");
    f.write(
        "parts/work.yaml",
        "widgets: {desk: {use: display, icon: ./new.svg, action: [./local]}}",
    );
    let replacement = f.write("parts/new.svg", "<svg/>");
    let layout = "imports: [parts/work.yaml]\nislands: [{widgets: [desk, projector]}]\nwidgets: {projector: {use: display}}";
    let helper = f.path("widgets/display/helper");
    watched(&f.invalid(layout, "expected an executable"), &helper);
    symlink("/bin/echo", &helper).unwrap();
    let snapshot = f.snapshot(layout);
    assert!(snapshot.get("config").is_some(), "{snapshot}");
    for file in [manifest, icon, panel, replacement, helper.clone()] {
        watched(&snapshot, &file);
    }
    let widgets = &snapshot["config"]["widgets"];
    assert_eq!(widgets[0]["action"], json!(["./local"]));
    assert!(widgets[0]["helper_versions"].get("action").is_none());
    assert_eq!(widgets[1]["action"], json!([helper, "toggle"]));
    assert!(
        widgets[1]["helper_versions"]["action"]
            .as_str()
            .unwrap()
            .contains("/helper?v=")
    );
    assert!(
        widgets[0]["icons"]["icon"][0]
            .as_str()
            .unwrap()
            .contains("/parts/new.svg?")
    );
    for w in widgets.as_array().unwrap() {
        assert_eq!(w["status"], json!([helper, "status"]));
        assert_eq!(w["slider"]["set"], json!([helper, "power", "{value}"]));
        assert_eq!(w["selection"]["set"], json!([helper, "mode", "{value}"]));
        assert!(
            w["popup"]["qml"]
                .as_str()
                .unwrap()
                .contains("/widgets/display/Panel.qml?")
        );
    }
}

#[test]
fn instances_resolve_directly_and_share_existing_placement_rules() {
    let f = Fixture::new();
    f.write("widgets/reading.yaml", "icon: R\naction: [echo]");
    let result = f.load(
        r#"
islands: [{widgets: [book, magazine]}]
widgets:
  reading: {size: 20}
  book: {use: reading, size: 15}
  magazine: {use: reading, size: 22}
"#,
    );
    assert_eq!(result["widgets"][0]["size"], 15);
    assert_eq!(result["widgets"][1]["size"], 22);
    f.invalid(
        "islands: [{widgets: [audio, speaker]}]\nwidgets: {speaker: {use: audio}}",
        "only one audio",
    );
    f.invalid(
        "islands: [{widgets: [first]}]\nwidgets: {first: {use: second}, second: {use: timer}}",
        "second: no definition",
    );
    f.invalid(
        "islands: []\nwidgets: {first: {use: ../unsafe}}",
        "widgets.first.use",
    );
    f.write("parts/mine.yaml", "widgets:\n  report:\n    use: missing");
    f.invalid(
        "imports: [parts/mine.yaml]\nislands: [{widgets: [report]}]",
        "mine.yaml: line 3: widgets.report.use",
    );
    let result = f.load("bar: {clock: {interactions: {left: 'popup:study'}}}\nislands: []\nwidgets: {study: {use: timer, label: Study}}");
    assert_eq!(result["auxiliary"][1]["id"], "study");
    assert_eq!(result["auxiliary"][1]["source"], "timer");
}

#[test]
fn dangling_definitions_fail_catalogue_checks_but_are_never_suggested() {
    let f = Fixture::new();
    symlink("missing.yaml", f.path("widgets/spare.yaml")).unwrap();
    f.load("islands: []");
    // The fixture checks the JSON catalogue's exit code against its errors.
    let catalogue = f.run("widgets");
    let spare = catalogue
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == "spare")
        .unwrap();
    assert_eq!(spare["placed"], false);
    assert!(
        spare["error"]
            .as_str()
            .unwrap()
            .contains("widgets/spare.yaml")
    );

    let snapshot = f.invalid(
        "islands: [{widgets: [sparr]}]",
        "Unknown definition 'sparr'",
    );
    assert!(
        !snapshot["error"]
            .as_str()
            .unwrap()
            .contains("Did you mean 'spare'?")
    );
    f.write("widgets/missing.yaml", "source: timer");
    f.invalid("islands: [{widgets: [sparr]}]", "Did you mean 'spare'?");
}

#[test]
fn catalogue_reports_definitions_hidden_by_an_instance_alias() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [clock]}]\nwidgets: {clock: {use: timer}}";
    f.write("widgets/clock.yaml", "source: clock");
    f.write("widgets/clock/widget.yaml", "source: clock");
    let config = f.load(layout);
    assert_eq!(config["widgets"][0]["source"], "timer");

    let rows = f.run("widgets");
    assert_eq!(rows[0]["settings"], config["widgets"][0]);
    assert_eq!(rows[0]["definition_id"], "timer");
    assert!(rows.as_array().unwrap().iter().any(|row| {
        row["id"] == "clock"
            && row["placed"] == false
            && row["error"]
                .as_str()
                .is_some_and(|e| e.contains("ambiguous widget 'clock'"))
    }));
}

#[test]
fn local_package_wins_over_bundled_and_conflicting_local_files_are_reported() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [study]}]\nwidgets: {study: {use: timer}}";
    let manifest = f.write("widgets/timer/widget.yaml", "source: stopwatch");
    assert_eq!(f.load(layout)["widgets"][0]["source"], "stopwatch");
    let flat = f.write("widgets/timer.yaml", "source: timer");
    let error = f.invalid(layout, "ambiguous widget 'timer'");
    watched(&error, &manifest);
    watched(&error, &flat);
}

#[test]
fn instances_resolve_settings_after_imports_profiles_and_resets() {
    let f = Fixture::new();
    f.write(
        "widgets/counter/widget.yaml",
        r#"
source: timer
settings:
  increment: {type: integer, min: 1, max: 10, default: 1, label: Add, description: Amount to add}
  unit: {type: choice, options: {rep: Reps, set: Sets}, default: set}
"#,
    );
    f.write(
        "shared.yaml",
        "widgets: {reps: {use: counter, settings: {increment: 2, unit: rep}}}",
    );
    f.write(
        "desk.yaml",
        "reset: [widgets.reps.settings.increment]\nwidgets: {sets: {settings: {increment: 4}}}",
    );
    let config = f.load(
        r#"
imports: [shared.yaml]
profiles: {desk: desk.yaml}
islands: [{widgets: [reps, sets]}]
widgets: {sets: {use: counter}}
"#,
    );
    let widgets = &config["widgets"];
    assert_eq!(widgets[0]["settings"], json!({"increment":2, "unit":"rep"}));
    assert_eq!(widgets[1]["settings"], json!({"increment":1, "unit":"set"}));
    assert!(widgets[0].get("setting_definitions").is_none());
    let rows = f.run("widgets");
    assert_eq!(rows[0]["settings"], widgets[0]);
    let specs = &rows[0]["setting_definitions"];
    assert_eq!(specs["increment"]["description"], "Amount to add");
    assert_eq!(specs["unit"]["options"]["rep"], "Reps");
    let result = f.with_profile("check", Some("desk"));
    let widgets = &result["config"]["widgets"];
    assert_eq!(
        widgets[0]["settings"],
        json!({"increment":1, "unit":"rep"}),
        "{result}"
    );
    assert_eq!(widgets[1]["settings"], json!({"increment":4, "unit":"set"}));
}

#[test]
fn setting_errors_point_to_the_declaration_or_the_imported_override() {
    let f = Fixture::new();
    let layout = "imports: [part.yaml]\nislands: [{widgets: [test]}]";
    let definition = |spec: &str| {
        f.write(
            "widgets/unit.yaml",
            &format!("source: timer\nsettings:\n  size: {{{spec}}}"),
        )
    };
    let instance = |value: &str| {
        f.write(
            "part.yaml",
            &format!("widgets:\n  test:\n    use: unit\n    settings:\n      size: {value}"),
        )
    };
    instance("3");
    for (spec, message) in [
        ("type: integer", "default"),
        ("type: integer, default: 0, min: 1", "must be at least 1"),
        (
            "type: integer, default: 2, min: 1, step: 2",
            "must follow step 2",
        ),
        ("type: integer, default: 3, step: 0", "positive integer"),
        (
            "type: number, default: 3, min: 4, max: 2",
            "must be at least min",
        ),
        ("type: number, default: 3, step: 1", "unknown option"),
        (
            "type: choice, default: bad, options: {a: A}",
            "expected one of a",
        ),
    ] {
        definition(spec);
        let error = f.invalid(layout, message);
        assert!(
            error["error"]
                .as_str()
                .unwrap()
                .contains("unit.yaml: line 3: unit.settings.size"),
            "{error}"
        );
    }
    for (spec, value, message) in [
        (
            "type: integer, default: 1, min: 1, step: 2",
            "4",
            "must follow step 2 starting at 1",
        ),
        ("type: integer, default: 1", "1.5", "32-bit integer"),
        ("type: integer, default: 1", "2147483648", "32-bit integer"),
        ("type: boolean, default: true", "'false'", "true or false"),
        (
            "type: number, default: 0, max: 1",
            "1.5",
            "must be at most 1",
        ),
        ("type: string, default: ''", "0", "expected text"),
        (
            "type: choice, default: a, options: {a: A}",
            "A",
            "expected one of a",
        ),
    ] {
        definition(spec);
        instance(value);
        let error = f.invalid(layout, message);
        assert!(
            error["error"]
                .as_str()
                .unwrap()
                .contains("part.yaml: line 5: widgets.test.settings.size"),
            "{error}"
        );
    }
    f.write("widgets/unit.yaml", "source: timer");
    f.invalid(layout, "unknown widget setting");
}

#[test]
fn number_settings_preserve_large_integer_bounds() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [sample]}]";
    let define = |spec: &str| {
        f.write(
            "widgets/sample.yaml",
            &format!("icon: X\nsettings:\n  n: {{type: number, {spec}}}\naction: [echo, '{{settings.n}}']"),
        )
    };
    define("default: 9007199254740992, max: 9007199254740992");
    let override_n = |n: &str| format!("{layout}\nwidgets: {{sample: {{settings: {{n: {n}}}}}}}");
    f.invalid(
        &override_n("9007199254740993"),
        "must be at most 9007199254740992",
    );
    define("default: 9007199254740993, min: 9007199254740993");
    assert_eq!(
        f.load(layout)["widgets"][0]["action"][1],
        "9007199254740993"
    );
    f.invalid(
        &override_n("9007199254740992.0"),
        "must be at least 9007199254740993",
    );
    define("default: -9007199254740993, min: -9007199254740992");
    f.invalid(layout, "must be at least -9007199254740992");
    define("default: 0, min: 9007199254740993, max: 9007199254740992");
    f.invalid(layout, "must be at least min");
}

#[test]
fn integer_settings_apply_decimal_steps_and_expand_as_integers() {
    let f = Fixture::new();
    f.write(
        "widgets/sample.yaml",
        "icon: X\nsettings:\n  n: {type: integer, default: 3.0, min: 1.0, max: 9.0, step: 2.0}\naction: [echo, '{settings.n}']",
    );
    let layout = "islands: [{widgets: [sample]}]";
    assert_eq!(f.load(layout)["widgets"][0]["action"][1], "3");
    let config = |n: &str| format!("{layout}\nwidgets: {{sample: {{settings: {{n: {n}}}}}}}");
    let widget = &f.load(&config("5.0"))["widgets"][0];
    assert_eq!(widget["settings"]["n"], 5);
    assert_eq!(widget["action"][1], "5");
    f.invalid(&config("4.0"), "must follow step 2 starting at 1");
}

#[test]
fn settings_are_substituted_once_as_single_command_arguments() {
    let f = Fixture::new();
    f.write(
        "widgets/sample.yaml",
        r#"
icon: X
settings:
  text: {type: string, default: '{settings.flag}'}
  flag: {type: boolean, default: false}
  amount: {type: number, min: 0, default: 0.5}
status: [echo, '{settings.text}', '{settings.flag}']
action: [echo, '{settings.amount}']
slider: {field: level, min: 0, max: 100, set: [echo, '{settings.text}', '{value}']}
selection: {field: mode, options: {a: A, b: B}, set: [echo, '{value}', '{settings.amount}']}
"#,
    );
    let layout = "islands: [{widgets: [sample]}]";
    let widget = &f.load(layout)["widgets"][0];
    assert_eq!(
        widget["status"],
        json!(["echo", "{settings.flag}", "false"])
    );
    assert_eq!(widget["action"], json!(["echo", "0.5"]));
    assert_eq!(
        widget["slider"]["set"],
        json!(["echo", "{settings.flag}", "{value}"])
    );
    assert_eq!(
        widget["selection"]["set"],
        json!(["echo", "{value}", "0.5"])
    );
    let config = |options: &str| format!("{layout}\nwidgets:\n  sample:\n    {options}");
    let text = r#"one 'two' "$HOME" three"#;
    let widget = &f.load(&config(&format!("settings: {{text: {}}}", json!(text))))["widgets"][0];
    assert_eq!(widget["status"], json!(["echo", text, "false"]));
    let widget = &f.load(&config("action: [local, '{settings.flag}']"))["widgets"][0];
    assert_eq!(widget["action"], json!(["local", "false"]));
    let widget = &f.load(&config(
        "action: [echo, '{settings.text} {settings.flag}', '{settings.a}{settings.b}', '--name={settings.text}']",
    ))["widgets"][0];
    assert_eq!(
        widget["action"],
        json!([
            "echo",
            "{settings.text} {settings.flag}",
            "{settings.a}{settings.b}",
            "--name={settings.text}"
        ])
    );
    f.invalid(&config("settings: {text: ''}"), "empty command argument");
    f.invalid(&config(r#"settings: {text: "a\0b"}"#), "null character");
    f.invalid(
        &config("action: [echo, '{settings.bad}']"),
        "unknown widget setting 'bad'",
    );
    f.invalid(
        &config("status: ['{settings.text}']"),
        "cannot select the executable",
    );
    f.invalid(
        &config("settings: {text: '{value}'}"),
        "conflicts with the {value} placeholder",
    );
}

#[test]
fn invalid_command_arguments_report_the_setting_and_the_command() {
    let f = Fixture::new();
    f.write(
        "widgets/message.yaml",
        "icon: M\nsettings:\n  text:\n    type: string\n    default: ''\naction: [echo, '{settings.text}']",
    );
    f.write(
        "desk.yaml",
        "widgets:\n  reminder:\n    settings:\n      text: ''",
    );
    f.write("pleat.yaml", "profiles: {desk: desk.yaml}\nislands: [{widgets: [reminder]}]\nwidgets: {reminder: {use: message}}");
    for (profile, source) in [
        (
            Some("desk"),
            "desk.yaml: line 4: widgets.reminder.settings.text",
        ),
        (None, "message.yaml: line 5: message.settings.text.default"),
    ] {
        let result = f.with_profile("check", profile);
        let error = result["error"].as_str().unwrap();
        assert!(error.contains(source), "{error}");
        assert!(error.contains("empty command argument"), "{error}");
        assert!(
            error.contains("message.yaml: line 6: reminder.action[1]"),
            "{error}"
        );
    }
}

#[test]
fn resources_can_be_combined_or_placed_independently() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [resources, gpu]}]\nwidgets: {resources: {metrics: [ram, cpu], monitor: [foot, btop]}}";
    let config = f.load(layout);
    let pair = &config["widgets"][0];
    assert_eq!(pair["metrics"], json!(["ram", "cpu"]));
    assert_eq!(pair["monitor"], json!(["foot", "btop"]));
    assert_eq!(
        pair["interactions"],
        json!({"left":"popup","right":"action"})
    );
    assert_eq!(config["widgets"][1]["metrics"], json!(["gpu"]));
    for bad in ["[]", "[cpu,cpu]", "[disk]"] {
        f.invalid(&layout.replace("[ram, cpu]", bad), "metrics");
    }
    f.invalid(
        "islands: [{widgets: [audio]}]\nwidgets: {audio: {metrics: [cpu]}}",
        "needs a resources widget",
    );
}

#[test]
fn partial_inspection_keeps_every_reference_and_reset() {
    use pleat::{Origin, inspect};
    let f = Fixture::new();
    f.write("widgets/demo.yaml", "icon: D\naction: [echo]\nsettings:\n  step: {type: integer, default: 1}\n  time: {type: integer, default: 3}\n  untouched: {type: integer, default: 4}");
    f.write(
        "base.yaml",
        "widgets: {demo: {settings: {step: 2, time: 5}}}",
    );
    f.write(
        "desk.yaml",
        "reset: [widgets.demo.settings]\nwidgets: {demo: {settings: {step: 1}}}",
    );
    let path = f.write("pleat.yaml","imports: [base.yaml]\nprofiles: {desk: desk.yaml}\nislands: [{widgets: [demo, missing, other]}]\nbar: {clock: {interactions: {left: 'popup:missing', right: 'popup:missing'}}}");
    let report = inspect(&path, Path::new("config"), Some("desk")).unwrap();
    assert_eq!(
        report.missing_definitions().into_iter().collect::<Vec<_>>(),
        ["missing", "other"]
    );
    assert_eq!(
        report
            .references
            .iter()
            .filter(|r| r.instance == "missing")
            .count(),
        3
    );
    let origins = &report.instances["demo"].origins;
    assert_eq!(
        &report.instances["demo"].settings,
        json!({"step": 1, "time": 3, "untouched": 4})
            .as_object()
            .unwrap()
    );
    assert!(matches!(origins["untouched"], Origin::Default));
    assert!(
        matches!(&origins["time"], Origin::Reset(site) if site.line==1 && site.file.ends_with("desk.yaml"))
    );
    assert!(matches!(&origins["step"], Origin::Override(site)
            if site.line == 2 && site.file.ends_with("desk.yaml") && site.path == "widgets.demo.settings.step"));
    assert!(f.with_profile("check", Some("desk")).get("error").is_some());

    f.write(
        "restore.yaml",
        "reset: [widgets.demo]\nwidgets: {demo: {label: Restored}}",
    );
    f.write(
        "desk.yaml",
        "imports: [restore.yaml]\nwidgets: {demo: {settings: {step: 1}}}",
    );
    let report = inspect(&path, Path::new("config"), Some("desk")).unwrap();
    let origins = &report.instances["demo"].origins;
    assert!(matches!(&origins["time"], Origin::Reset(site) if site.file.ends_with("restore.yaml")));
    assert!(matches!(&origins["step"], Origin::Override(site) if site.file.ends_with("desk.yaml")));
    assert!(matches!(origins["untouched"], Origin::Default));
}

#[test]
fn human_check_explains_shared_activities_and_profile_source() {
    let run = |args: &[&str]| {
        Command::new(env!("CARGO_BIN_EXE_pleat"))
            .args(["check", "--config", "config/examples/instances.yaml"])
            .env("PLEAT_PROFILE", "base")
            .args(args)
            .output()
            .unwrap()
    };
    let text = String::from_utf8(run(&[]).stdout).unwrap();
    for expected in [
        "base (PLEAT_PROFILE)",
        "1 island, 1 bar widget, 2 activities",
        "tally",
        "left of clock",
        "right of clock",
        "increment 2",
    ] {
        assert!(text.contains(expected), "{text}");
    }
    assert!(
        String::from_utf8(run(&["--profile", "base"]).stdout)
            .unwrap()
            .contains("base (--profile)")
    );
}

#[test]
fn lookup_explains_shadowed_definitions_and_popup_gestures() {
    let f = Fixture::new();
    let file = f.write("pleat.yaml", "islands: [{widgets: [clock]}]\nwidgets:\n  clock: {use: timer, interactions: {right: 'popup:journal'}}\n  journal: {use: timer}");
    f.write("widgets/clock.yaml", "source: clock");
    let cli = |args: &[&str]| {
        let output = Command::new(env!("CARGO_BIN_EXE_pleat"))
            .args(args)
            .arg("--config")
            .arg(&file)
            .args(["--profile", "base"])
            .output()
            .unwrap();
        assert!(output.status.success(), "{output:?}");
        String::from_utf8(output.stdout).unwrap()
    };
    let show = cli(&["widget", "show", "clock"]);
    assert_eq!(show, cli(&["widgets", "show", "clock"]));
    let (instance, definition) = show.split_once("Definition · clock").unwrap();
    assert!(instance.contains("timer") && definition.contains("widgets/clock.yaml"));
    let list = cli(&["widgets"]);
    assert!(
        list.contains("journal") && list.contains("clock.right opens popup"),
        "{list}"
    );
    assert!(!list.contains("widgets/clock.yaml"));

    // A label override is a package dependency, not another placement.
    f.write("widgets/journal.yaml", "source: timer");
    f.write(
        "pleat.yaml",
        "islands: [{widgets: [clock]}]
widgets:
  clock: {use: timer, interactions: {right: 'popup:journal'}}
  journal: {label: Clock}
  dormant: {use: timer, interactions: {left: 'popup:journal'}}",
    );
    let popup = cli(&["widget", "show", "journal"]);
    assert!(popup.contains("clock.right opens popup"), "{popup}");
    assert!(
        !popup.contains("unplaced") && !popup.contains("dormant.left"),
        "{popup}"
    );
}

#[test]
fn check_warns_about_unplaced_aliases_without_loading_them() {
    let f = Fixture::new();
    let path = f.write("pleat.yaml", "islands: []\nprofiles: {desk: desk.yaml}");
    f.write(
        "desk.yaml",
        "widgets:\n  lost:\n    use: timee\n  spare: {use: timer}",
    );
    let check = |profile: &str| {
        Command::new(env!("CARGO_BIN_EXE_pleat"))
            .arg("check")
            .arg("--config")
            .arg(&path)
            .args(["--profile", profile])
            .output()
            .unwrap()
    };
    assert!(check("base").stderr.is_empty());
    let output = check("desk");
    assert!(output.status.success(), "{output:?}");
    let warning = String::from_utf8(output.stderr).unwrap();
    for detail in [
        "desk.yaml:3",
        "lost",
        "timee",
        "Did you mean 'timer'?",
        "pleat widgets",
    ] {
        assert!(warning.contains(detail), "{warning}");
    }
    assert!(!warning.contains("spare"));
    let json = f.with_profile("check", Some("desk"));
    assert_eq!(json["config"]["widgets"], json!([]));
    assert!(json.get("inspection").is_none());
    assert!(
        !json["watch"]
            .as_array()
            .unwrap()
            .contains(&json!(f.path("widgets")))
    );
    f.write(
        "desk.yaml",
        "islands: [{widgets: [lost]}]\nwidgets: {lost: {use: timee}}",
    );
    let output = check("desk");
    assert!(!output.status.success());
    let error = String::from_utf8(output.stderr).unwrap();
    assert!(
        error.contains("Missing definition 'timee'") && !error.contains("Unplaced"),
        "{error}"
    );

    f.write("desk.yaml", "widgets: {lost: {use: timee}}");
    f.write("widgets/timee.yaml", "invalid: [");
    assert!(check("desk").stderr.is_empty());
}

#[test]
fn check_uses_runtime_dependencies_in_both_formats() {
    let f = Fixture::new();
    let check = || {
        Command::new(env!("CARGO_BIN_EXE_pleat"))
            .env_remove("PLEAT_PROFILE")
            .arg("check")
            .arg("--config")
            .arg(f.path("pleat.yaml"))
            .output()
            .unwrap()
    };
    for layout in [
        "islands: [{widgets: [audio]}]\nwidgets: {unused: {use: missing}}",
        "islands: [{widgets: [clock]}]\nbar: {clock: {interactions: {left: 'popup:missing'}}}",
        "islands: [{widgets: [first]}]\nwidgets: {first: {use: timer, interactions: {left: 'popup:second'}}, second: {use: timer, interactions: {left: 'popup:missing'}}}",
    ] {
        f.load(layout);
        let result = check();
        assert!(result.status.success(), "{result:?}");
    }
    f.invalid("islands: [{widgets: [missing, other]}]", "missing");
    let output = check();
    assert!(!output.status.success());
    let error = String::from_utf8(output.stderr).unwrap();
    for name in ["missing", "other"] {
        assert!(
            error.contains(&format!("Missing definition '{name}'")),
            "{error}"
        );
    }
}

#[test]
fn missing_definitions_do_not_hide_rejected_settings() {
    let f = Fixture::new();
    f.write(
        "widgets/tally.yaml",
        "source: timer\nsettings: {increment: {type: integer, default: 1, min: 1, max: 10}}",
    );
    for (order, primary) in [
        ("tally, lost", "must be at most 10"),
        ("lost, tally", "Unknown definition 'lost'"),
    ] {
        let yaml = format!(
            "islands: [{{widgets: [{order}]}}]\nwidgets: {{tally: {{settings: {{increment: 11}}}}}}"
        );
        let snapshot = f.invalid(&yaml, primary);
        assert!(snapshot.get("errors").is_none());
        let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
        assert_eq!(report.errors.len(), 2);
        assert_eq!(snapshot["error"], report.errors[0].to_string());
        let setting = report
            .errors
            .iter()
            .find_map(pleat::LayoutError::rejected_setting)
            .unwrap();
        assert_eq!(setting.received, 11);
        assert_eq!(setting.site.line, 2);
        let errors = f.check_errors();
        assert!(errors.contains("Missing definition 'lost'"), "{errors}");
        assert!(
            errors.contains("increment") && errors.contains("11"),
            "{errors}"
        );
        assert!(!errors.contains("Install each missing package"), "{errors}");
    }
}

#[test]
fn inspection_keeps_failed_relationships_and_successful_providers() {
    let f = Fixture::new();
    f.write("widgets/plain.yaml", "icon: P\naction: [echo]");
    for (yaml, message) in [
        (
            "islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [battery]}}]",
            "dynamic activity 'battery'",
        ),
        (
            "islands: [{widgets: [timer]}]\nwidgets: {timer: {interactions: {right: 'popup:plain'}}}",
            "plain has no popup",
        ),
        (
            "islands: [{widgets: [audio, other]}]\nwidgets: {other: {use: audio}}",
            "only one audio",
        ),
        (
            "islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [timer], feedback: [timer]}}]",
            "dynamic feedback timer",
        ),
    ] {
        f.invalid(yaml, message);
        let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
        assert!(!report.instances.is_empty());
        assert_eq!(report.errors.len(), 1, "{yaml}");
        let problem = &report.errors[0];
        assert!(problem.to_string().contains(message), "{problem}");
        match &problem.failure {
            pleat::Failure::MultipleAudio(ids) => assert_eq!(ids, &["audio", "other"]),
            _ => assert!(problem.site().unwrap().file.ends_with("pleat.yaml")),
        }
    }
}

#[test]
fn independent_role_errors_survive_missing_providers() {
    let f = Fixture::new();
    f.write("widgets/plain.yaml", "icon: P\naction: [echo]");
    f.invalid(
        "islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [battery]}
  - widgets: [lost, audio, speaker, timer]
widgets:
  timer: {interactions: {right: 'popup:plain'}}
  speaker: {use: audio}",
        "Unknown definition 'lost'",
    );
    let errors = f.check_errors();
    for problem in [
        "Missing definition 'lost'",
        "activity 'battery'",
        "plain has no popup",
        "only one audio",
    ] {
        assert_eq!(errors.matches(problem).count(), 1, "{errors}");
    }
}

#[test]
fn invalid_clock_does_not_stop_independent_dependency_checks() {
    let f = Fixture::new();
    f.invalid(
        "islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: [missing-activity]}
  - widgets: [timer, lost]
widgets:
  timer: {interactions: {right: 'popup:missing-target'}}
bar:
  clock: {interactions: {left: 'popup:from-clock', scroll: adjust}}",
        "unsupported binding",
    );
    let errors = f.check_errors();
    assert!(errors.contains("unsupported binding"), "{errors}");
    for name in ["lost", "missing-activity", "missing-target", "from-clock"] {
        assert_eq!(
            errors
                .matches(&format!("Missing definition '{name}'"))
                .count(),
            1,
            "{errors}"
        );
    }
}

#[test]
fn broken_providers_keep_their_effective_shortcuts_and_source_sites() {
    let f = Fixture::new();
    let check = |source: &str, reason: &str, file: &str, line: usize| {
        f.invalid(
            &format!("islands: [{{widgets: [lost]}}]\nwidgets:\n  lost:\n{source}"),
            reason,
        );
        let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
        let target = report.references_to("absent").next().unwrap();
        assert!(target.site.file.ends_with(file));
        assert_eq!(target.site.line, line);
        assert!(report.references_to("disabled").next().is_none());
        let errors = f.check_errors();
        assert!(errors.contains("Missing definition 'absent'"), "{errors}");
        assert!(errors.contains("lost.right opens popup"), "{errors}");
        assert!(!errors.contains("disabled"), "{errors}");
    };
    let explicit = "    interactions: {right: 'popup:absent'}";
    check(explicit, "Unknown definition 'lost'", "pleat.yaml", 4);
    f.write("widgets/lost.yaml", "icon: [");
    check(explicit, "lost.yaml", "pleat.yaml", 4);
    f.write(
        "widgets/lost.yaml",
        "source: timer\ninteractions: {left: 'popup:disabled', right: 'popup:absent'}",
    );
    check(
        "    settings: {nonexistent: 1}\n    interactions: {left: none}",
        "unknown widget setting",
        "lost.yaml",
        2,
    );
    check(
        "    settings: {nonexistent: 1}\n    interactions: {left: none, right: 'popup:absent'}",
        "unknown widget setting",
        "pleat.yaml",
        5,
    );
}

#[test]
fn placements_are_distinct_from_feedback_and_popup_dependencies() {
    use pleat::ReferenceKind::*;
    let f = Fixture::new();
    let config = f.load(
        "islands:
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: {left: [timer]}, feedback: [audio]}
  - widgets: [timer, audio]
bar: {clock: {interactions: {middle: 'popup:timer'}}}
widgets:
  timer: {interactions: {right: 'popup:note'}}
  note: {use: timer}",
    );
    let ids = |key: &str| {
        config[key]
            .as_array()
            .unwrap()
            .iter()
            .map(|w| w["id"].as_str().unwrap())
            .collect::<Vec<_>>()
    };
    assert_eq!(ids("widgets"), ["timer", "audio"]);
    assert_eq!(ids("auxiliary"), ["bar.clock", "note"]);
    let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
    let timer = report.placements_of("timer").collect::<Vec<_>>();
    assert_eq!(timer.len(), 2);
    assert!(matches!(&timer[0].kind, Activity { side, .. } if side.as_deref() == Some("left")));
    assert_eq!(timer[0].site.line, 4);
    assert!(matches!(&timer[1].kind, Button { position, .. } if position == "right"));
    assert_eq!(timer[1].site.line, 5);
    assert_eq!(report.placements_of("audio").count(), 1);
    assert!(
        report
            .references_to("audio")
            .any(|r| matches!(r.kind, Feedback))
    );
    assert_eq!(report.placements_of("note").count(), 0);
    assert_eq!(report.incoming_shortcuts("timer").count(), 1);
    assert_eq!(report.incoming_shortcuts("note").count(), 1);
    assert_eq!(report.references_to("timer").count(), 5);
    assert_eq!(
        report
            .active_instances()
            .map(|(id, _)| id)
            .collect::<Vec<_>>(),
        ["timer", "audio", "note"]
    );
}

#[test]
fn human_setting_errors_keep_the_validator_reason_and_received_value() {
    let f = Fixture::new();
    f.write(
        "widgets/plain.yaml",
        "icon: D
action: [echo]
settings:
  increment: {type: integer, default: 2}
  stepper: {type: integer, default: 2, step: 2}
  offset: {type: integer, default: 1, min: 1, step: 2}",
    );
    for (key, value, reason) in [
        ("increment", 2147483648_i64, "expected a 32-bit integer"),
        ("increment", -2147483649, "expected a 32-bit integer"),
        ("stepper", 3, "must follow step 2 starting at 0"),
        ("offset", 4, "must follow step 2 starting at 1"),
    ] {
        f.invalid(
            &format!("islands: [{{widgets: [plain]}}]\nwidgets: {{plain: {{settings: {{{key}: {value}}}}}}}"),
            reason,
        );
        let errors = f.check_errors();
        assert!(errors.contains(reason), "{errors}");
        assert!(errors.contains(&format!("received {value}")), "{errors}");
        assert!(
            errors.contains(&format!("widgets.plain.settings.{key}")),
            "{errors}"
        );
    }
}

#[test]
fn profile_suggestions_only_include_selectable_names() {
    let f = Fixture::new();
    let layout = "islands: []\nprofiles: {laptop: laptop.yaml}";
    f.invalid(
        &format!("{layout}\nmachines: {{desktop: bas}}"),
        "needs a declared profile",
    );
    let errors = f.check_errors();
    assert!(errors.contains("Available profiles: laptop."), "{errors}");
    assert!(!errors.contains("base"), "{errors}");
    f.invalid(
        &format!("{layout}\nmachines: {{desktop: lapto}}"),
        "Did you mean 'laptop'?",
    );
    f.invalid(
        "islands: []\nmachines: {desktop: bas}",
        "needs a declared profile",
    );
    assert!(!f.check_errors().contains("Available profiles"));
    f.write("pleat.yaml", layout);
    let explicit = f.with_profile("check", Some("bas"));
    assert!(
        explicit["error"]
            .as_str()
            .unwrap()
            .contains("Did you mean 'base'?")
    );
}

#[test]
fn definition_suggestions_only_include_usable_paths() {
    let f = Fixture::new();
    let layout = "islands: [{widgets: [zaar]}]\nwidgets: {unused: {use: zaac}}";
    fs::create_dir(f.path("widgets/zaab.yaml")).unwrap();
    f.invalid(layout, "Unknown definition 'zaar'");
    assert!(!f.check_errors().contains("Did you mean"));
    f.write("widgets/zaab/widget.yaml", "source: timer");
    f.invalid(layout, "Did you mean 'zaab'?");
    assert_eq!(f.check_errors().matches("Did you mean 'zaab'?").count(), 2);
    f.write("widgets/zaad.yaml", "source: timer");
    f.write("widgets/zaad/widget.yaml", "source: timer");
    f.invalid(
        "islands: [{widgets: [zaadd]}]",
        "Unknown definition 'zaadd'",
    );
    assert!(!f.check_errors().contains("Did you mean 'zaad'?"));
}

#[test]
fn failed_clock_replacements_do_not_activate_automatic_clock_shortcuts() {
    let f = Fixture::new();
    f.write(
        "widgets/custom.yaml",
        "source: clock\npopup: {qml: Missing.qml}",
    );
    for (desk, reason) in [
        (
            "use: clock, settings: {unknown: 1}",
            "unknown widget setting",
        ),
        ("use: custom", "Missing.qml"),
    ] {
        let yaml = format!(
            "islands: [{{widgets: [desk, audio]}}]
bar:
  clock: {{interactions: {{left: 'popup:missing', middle: 'popup:other'}}}}
widgets:
  desk: {{{desk}}}
  other: {{use: audio}}"
        );
        f.invalid(&yaml, reason);
        let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
        assert_eq!(report.errors.len(), 1, "{:?}", report.errors);
        assert_eq!(report.incoming_shortcuts("missing").count(), 0);
        assert!(!report.instances.contains_key("other"));
        f.invalid(
            &format!("{yaml}\n  audio: {{interactions: {{middle: 'popup:bar.clock'}}}}"),
            reason,
        );
        let errors = f.check_errors();
        assert!(errors.contains("popup target 'bar.clock'"), "{errors}");
        assert!(!errors.contains("Missing definition"), "{errors}");
    }

    // An explicit clock remains active. An unavailable definition has no known source.
    for (buttons, desk) in [
        ("bar.clock, desk", "use: clock, settings: {unknown: 1}"),
        ("desk", "use: unknown-clock"),
    ] {
        let yaml = format!(
            "islands: [{{widgets: [{buttons}]}}]\nbar: {{clock: {{interactions: {{left: 'popup:missing'}}}}}}\nwidgets: {{desk: {{{desk}}}}}"
        );
        f.write("pleat.yaml", &yaml);
        assert!(f.check_errors().contains("Missing definition 'missing'"));
    }
}

#[test]
fn invalid_instance_ids_keep_explicit_dependencies_without_becoming_paths() {
    let f = Fixture::new();
    f.invalid(
        "islands: [{widgets: [BadName]}]
widgets:
  BadName:
    use: missing-pkg
    interactions:
      left: 'popup:also-missing'",
        "invalid widget ID 'BadName'",
    );
    let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
    assert_eq!(
        report.missing_definitions().into_iter().collect::<Vec<_>>(),
        ["also-missing", "missing-pkg"]
    );
    let shortcut = report.incoming_shortcuts("also-missing").next().unwrap();
    assert_eq!(shortcut.site.line, 6);
    assert_eq!(shortcut.site.path, "widgets.BadName.interactions.left");
    let errors = f.check_errors();
    for message in [
        "invalid widget ID 'BadName'",
        "Missing definition 'missing-pkg'",
        "Missing definition 'also-missing'",
    ] {
        assert!(errors.contains(message), "{errors}");
    }

    f.write(
        "private.yaml",
        "source: timer\ninteractions: {left: 'popup:never'}",
    );
    let snapshot = f.invalid("islands: [{widgets: ['../private']}]\nwidgets: {'../private': {interactions: {right: 'popup:absent'}}}", "invalid widget ID '../private'");
    assert!(
        !snapshot["watch"]
            .as_array()
            .unwrap()
            .iter()
            .any(|p| p.as_str().unwrap().contains("private"))
    );
    let errors = f.check_errors();
    assert!(
        errors.contains("Missing definition 'absent'") && !errors.contains("never"),
        "{errors}"
    );
}

#[test]
fn invalid_popup_reports_every_gesture_together() {
    let f = Fixture::new();
    f.write("widgets/plain.yaml", "icon: P\naction: [echo]");
    f.write("links.yaml", "widgets:\n  timer:\n    interactions:\n      left: 'popup:plain'\n      middle: 'popup:plain'");
    f.invalid("imports: [links.yaml]\nislands: [{widgets: [timer, audio]}]\nwidgets: {audio: {interactions: {right: 'popup:plain'}}}", "plain has no popup");
    let report = pleat::inspect(&f.path("pleat.yaml"), Path::new("config"), None).unwrap();
    assert_eq!(report.incoming_shortcuts("plain").count(), 3);
    assert_eq!(report.errors.len(), 1);
    let errors = f.check_errors();
    assert_eq!(errors.matches("plain has no popup").count(), 1, "{errors}");
    for site in [
        "links.yaml: line 4: widgets.timer.interactions.left",
        "links.yaml: line 5: widgets.timer.interactions.middle",
        "pleat.yaml: line 3: widgets.audio.interactions.right",
    ] {
        assert!(errors.contains(site), "{errors}");
    }
    assert_eq!(report.errors[0].site().unwrap().line, 4);
}

fn failed_diagnostic(home: &Path, config: &Path, args: &[&str]) -> String {
    let out = Command::new(env!("CARGO_BIN_EXE_pleat"))
        .env_remove("PLEAT_PROFILE")
        .env("HOME", home)
        .args(args)
        .arg("--config")
        .arg(config)
        .output()
        .unwrap();
    assert_eq!(out.status.code(), Some(1), "{out:?}");
    String::from_utf8([out.stdout, out.stderr].concat()).unwrap()
}

#[test]
fn only_human_diagnostics_shorten_home_paths() {
    let f = Fixture::new();
    let home = f.path("my home");
    let layout = f.write(
        "my home/lab/bad file.yaml",
        "islands: [{widgets: [timer]}]\nwidgets: {timer: {interactions: {left: 'popup:absent'}}}",
    );
    let run = |config: &Path, args: &[&str]| failed_diagnostic(&home, config, args);
    let errors = run(&layout, &["check"]);
    assert!(errors.contains("~/lab/bad file.yaml:2"), "{errors}");
    assert_eq!(
        errors.matches("timer.left opens popup").count(),
        1,
        "{errors}"
    );
    assert!(
        errors.contains("--config ~/'lab/bad file.yaml'"),
        "{errors}"
    );
    assert!(!errors.contains(home.to_str().unwrap()), "{errors}");
    let result: Value = serde_json::from_str(&run(&layout, &["check", "--json"])).unwrap();
    assert!(
        result["error"]
            .as_str()
            .unwrap()
            .contains(layout.to_str().unwrap())
    );
    assert_eq!(result["path"], json!(layout));

    f.write("my home/lab/widgets/plain.yaml", "icon: P");
    let listing = run(&layout, &["widgets"]);
    assert!(listing.contains("~/lab/widgets/plain.yaml"), "{listing}");
    assert!(!listing.contains(home.to_str().unwrap()), "{listing}");
    f.write(
        "my home/lab/bad file.yaml",
        "islands: [{widgets: [timer]}]\nwidgets: {timer: {settings: {unknown: 1}}}",
    );
    let errors = run(&layout, &["check"]);
    assert!(errors.contains("~/lab/bad file.yaml: line 2"), "{errors}");
    f.write("my home/lab/bad file.yaml", "islands: wrong");
    let errors = run(&layout, &["check"]);
    assert!(errors.contains("~/lab/bad file.yaml: line 1"), "{errors}");
    for dir in ["my home-extra", "my home:backup"] {
        let sibling = f.write(&format!("{dir}/bad.yaml"), "islands: wrong");
        let errors = run(&sibling, &["check"]);
        assert!(errors.contains(sibling.to_str().unwrap()), "{errors}");
    }
}

#[test]
fn suggestions_respect_the_selected_instance_and_definition_names() {
    let f = Fixture::new();
    f.write(
        "desk.yaml",
        "widgets: {timer: {use: nomatch}, countdown: {use: timer}}",
    );
    for target in ["timee", "countdow"] {
        for layout in [
            format!("islands: [{{widgets: [{target}]}}]"),
            format!("islands: []\nbar: {{clock: {{interactions: {{left: 'popup:{target}'}}}}}}"),
            format!(
                "islands: [{{position: center, widgets: [bar.clock], dynamic: {{activities: [{target}]}}}}]"
            ),
        ] {
            f.write(
                "pleat.yaml",
                &format!("profiles: {{desk: desk.yaml}}\n{layout}"),
            );
            let base = f.with_profile("check", Some("base"));
            let desk = f.with_profile("check", Some("desk"));
            let base_error = base["error"].as_str().unwrap();
            let desk_error = desk["error"].as_str().unwrap();
            assert_eq!(
                base_error.contains("Did you mean 'timer'?"),
                target == "timee",
                "{base_error}"
            );
            assert!(
                !desk_error.contains("Did you mean 'timer'?"),
                "{desk_error}"
            );
            assert_eq!(
                desk_error.contains("Did you mean 'countdown'?"),
                target == "countdow",
                "{desk_error}"
            );
        }
    }
    // Explicit use always refers directly to a definition, even when shadowed.
    f.invalid(
        "islands: [{widgets: [button]}]\nwidgets: {button: {use: timee}, timer: {use: nomatch}}",
        "Did you mean 'timer'?",
    );
    let snapshot = f.invalid("islands: [{widgets: [button]}]\nwidgets: {button: {use: countdow}, countdown: {use: timer}}", "Unknown definition 'countdow'");
    assert!(!snapshot["error"].as_str().unwrap().contains("Did you mean"));
}

#[test]
fn grouped_missing_definitions_keep_both_kinds_of_suggestion() {
    let f = Fixture::new();
    for (buttons, primary) in [
        ("timex, chosen", "timea"),
        ("chosen, timex", "timer"),
        ("timex", "timea"),
    ] {
        let yaml = format!(
            "islands: [{{widgets: [{buttons}]}}]
widgets:
  chosen: {{use: timex}}
  timea: {{use: timer}}"
        );
        f.invalid(&yaml, &format!("Did you mean '{primary}'?"));
        let errors = f.check_errors();
        assert_eq!(
            errors.contains("chosen  right island"),
            buttons.contains("chosen")
        );
        assert!(!errors.contains("Unplaced"), "{errors}");
        for message in [
            "Missing definition 'timex'",
            "timex  right island",
            "chosen  uses timex",
            "Instance 'timex': Did you mean 'timea'?",
            "Definition in `use`: Did you mean 'timer'?",
        ] {
            assert_eq!(errors.matches(message).count(), 1, "{errors}");
        }
    }
}

#[test]
fn rejected_values_are_literal_even_when_they_contain_a_source_path() {
    let f = Fixture::new();
    let home = f.root.path();
    f.write(
        "widgets/demo.yaml",
        "source: timer\nsettings: {increment: {type: integer, default: 1}}",
    );
    let file = f.path("pleat.yaml");
    let literal = format!(
        "read {}/notes and {}: line 4: widgets.demo.settings.increment",
        home.display(),
        file.display()
    );
    let layout = format!(
        "islands: [{{widgets: [demo]}}]\nwidgets:\n  demo:\n    settings: {{increment: '{literal}'}}"
    );
    f.write("pleat.yaml", &layout);
    for command in ["check", "widgets"] {
        let errors = failed_diagnostic(home, &file, &[command]);
        assert!(
            errors.contains(&format!("received {literal:?}")),
            "{errors}"
        );
        assert!(
            errors.contains("~/pleat.yaml: line 4: widgets.demo.settings.increment"),
            "{errors}"
        );
        let json = failed_diagnostic(home, &file, &[command, "--json"]);
        let result: Value = serde_json::from_str(&json).unwrap();
        let message = if command == "check" {
            &result["error"]
        } else {
            &result[0]["error"]
        };
        let error = message.as_str().unwrap();
        assert!(error.contains(&format!("received {literal:?}")), "{error}");
        assert!(
            error.contains(&format!("{}: line 4:", file.display())),
            "{error}"
        );
        assert!(!error.contains("~/pleat.yaml"), "{error}");
    }
}

#[test]
fn failed_checks_report_the_selected_profile_only_after_selection() {
    let f = Fixture::new();
    let host = fs::read_to_string("/proc/sys/kernel/hostname").unwrap();
    let path = f.write("pleat.yaml", &format!(
        "profiles: {{desk: desk.yaml}}\nmachines: {{'{}': desk}}\nislands: [{{widgets: [absent]}}]", host.trim()
    ));
    f.write("desk.yaml", "islands: [{widgets: [lost]}]");
    let run = |args: &[&str], env: Option<&str>| {
        let mut check = Command::new(env!("CARGO_BIN_EXE_pleat"));
        check.env_remove("PLEAT_PROFILE");
        if let Some(value) = env {
            check.env("PLEAT_PROFILE", value);
        }
        let out = check
            .args(["check", "--config"])
            .arg(&path)
            .args(args)
            .output()
            .unwrap();
        assert_eq!(out.status.code(), Some(1), "{out:?}");
        assert!(out.stdout.is_empty());
        String::from_utf8(out.stderr).unwrap()
    };
    for (args, env, expected) in [
        (&["--profile", "desk"][..], Some("base"), "desk (--profile)"),
        (&[], Some("desk"), "desk (PLEAT_PROFILE)"),
        (&[], None, "desk (hostname match)"),
        (&["--profile", "base"], None, "base (--profile)"),
    ] {
        let error = run(args, env);
        assert!(
            error.contains(expected) && error.contains("pleat.yaml"),
            "{error}"
        );
    }
    let error = run(&["--profile", "unknown"], None);
    assert!(!error.contains("Profile "), "{error}");
    f.write("pleat.yaml", "islands: [{widgets: [absent]}]");
    assert!(run(&[], None).contains("base (fallback)"));
    f.write("pleat.yaml", "imports: [missing.yaml]\nislands: []");
    assert!(run(&[], None).contains("base (fallback)"));
    f.write("pleat.yaml", "islands: [");
    assert!(!run(&[], None).contains("Profile "));
}

#[test]
fn nested_imports_and_ambiguous_definitions_shorten_only_human_paths() {
    let f = Fixture::new();
    let home = f.root.path();
    let file = f.write("pleat.yaml", "profiles: {desk: desk.yaml}\nislands: []");
    f.write("desk.yaml", "imports: [part.yaml]");
    f.write("part.yaml", "imports: [missing.yaml]");
    let args = ["check", "--profile", "desk"];
    let error = failed_diagnostic(home, &file, &args);
    assert!(error.contains("desk (--profile)"), "{error}");
    assert!(!error.contains(home.to_str().unwrap()), "{error}");
    let json = f.with_profile("check", Some("desk"));
    for name in ["pleat.yaml", "desk.yaml", "part.yaml", "missing.yaml"] {
        assert!(error.contains(&format!("~/{name}")), "{error}");
        assert!(
            json["error"]
                .as_str()
                .unwrap()
                .contains(f.path(name).to_str().unwrap()),
            "{json}"
        );
    }

    for (fragment, problem) in [
        ("imports: [pleat.yaml]", "import cycle at ~/pleat.yaml"),
        ("islands: wrong", "~/part.yaml: line 1"),
        (
            "islands: []\nislands: []",
            "~/part.yaml: line 2: duplicate key",
        ),
        ("islands: [", "~/part.yaml: unclosed"),
    ] {
        f.write("part.yaml", fragment);
        let error = failed_diagnostic(home, &file, &args);
        assert!(error.contains(problem), "{error}");
        assert!(!error.contains(home.to_str().unwrap()), "{error}");
    }

    f.write("pleat.yaml", "islands: [{widgets: [demo]}]");
    f.write("widgets/demo.yaml", "source: timer");
    f.write("widgets/demo/widget.yaml", "source: timer");
    for command in ["check", "widgets"] {
        let error = failed_diagnostic(home, &file, &[command]);
        assert!(!error.contains(home.to_str().unwrap()), "{error}");
        let json = f.run(command);
        let message = if command == "check" {
            &json["error"]
        } else {
            &json[0]["error"]
        };
        for name in ["widgets/demo.yaml", "widgets/demo/widget.yaml"] {
            assert!(error.contains(&format!("~/{name}")), "{error}");
            assert!(
                message
                    .as_str()
                    .unwrap()
                    .contains(f.path(name).to_str().unwrap()),
                "{message}"
            );
        }
    }
}

#[test]
fn runtime_comparisons_point_to_the_resolved_providers_and_keep_each_placement() {
    let f = Fixture::new();
    let private = |yaml: &str| {
        f.write("pleat.yaml", yaml);
        let public = f.run("check");
        let mut report = f.json(&["check", "--runtime-report"], None);
        let map = report.as_object_mut().unwrap().remove("instances").unwrap();
        assert_eq!(report, public);
        for (id, item) in map.as_object().unwrap() {
            let slot = &item["provider"];
            let provider =
                &report["config"][slot[0].as_str().unwrap()][slot[1].as_u64().unwrap() as usize];
            assert_eq!(provider["id"], *id);
            assert!(item.get("settings").is_none());
        }
        map
    };
    let layout = "islands:
  - id: hub
    position: center
    widgets: [bar.clock]
    dynamic: {activities: {left: [work]}, feedback: [audio]}
  - id: tools
    widgets: [audio, work]
widgets:
  work: {use: timer, interactions: {right: 'popup:note'}}
  note: {use: timer}
  dormant: {use: timer}
bar: {clock: {interactions: {middle: 'popup:work'}}}";
    let instances = private(layout);
    assert_eq!(instances.as_object().unwrap().len(), 4);
    assert_eq!(instances["work"]["definition"], "timer");
    assert_eq!(
        instances["work"]["placements"],
        json!([
            {"role":"activity","island":"hub","side":"left","index":0,"order":0},
            {"role":"button","island":"tools","position":"right","index":1,"order":0}
        ])
    );
    assert_eq!(
        instances["audio"]["placements"].as_array().unwrap().len(),
        1
    );
    assert_eq!(instances["note"]["placements"], json!([]));
    assert_eq!(instances["bar.clock"]["placements"][0]["island"], "hub");
    assert_eq!(instances, private(&format!("\n\n{layout}")));
    assert_eq!(private("islands: []")["bar.clock"]["placements"], json!([]));

    let center =
        "{id: hub, position: center, widgets: [bar.clock], dynamic: {activities: [timer]}}";
    let right = "{id: tools, widgets: [timer]}";
    let shared = private(&format!("islands: [{center}, {right}]"));
    let swapped = private(&format!("islands: [{right}, {center}]"));
    assert_eq!(shared["timer"], swapped["timer"]);

    let first = "{id: one, widgets: [timer]}";
    let second = "{id: two, widgets: [stopwatch]}";
    let left = "{id: tools, position: left, widgets: [audio]}";
    let original = private(&format!("islands: [{first}, {left}, {second}]"));
    let reordered = private(&format!("islands: [{second}, {first}, {left}]"));
    let regrouped = private(&format!("islands: [{left}, {first}, {second}]"));
    for id in ["timer", "stopwatch"] {
        assert_ne!(original[id]["placements"], reordered[id]["placements"]);
        assert_eq!(original[id]["placements"], regrouped[id]["placements"]);
    }
    assert_eq!(
        original["audio"]["placements"],
        reordered["audio"]["placements"]
    );
}

#[test]
fn runtime_rejection_preserves_the_validator_reason_without_changing_check_json() {
    let f = Fixture::new();
    f.write(
        "widgets/demo.yaml",
        "source: timer\nsettings: {stepper: {type: integer, default: 2, step: 2}}",
    );
    for (key, value, reason, declared) in [
        ("stepper", "2147483648", "expected a 32-bit integer", true),
        ("stepper", "3", "must follow step 2 starting at 0", true),
        (
            "stepper",
            "[1,2]",
            "expected a boolean, number or text",
            false,
        ),
        ("removed", "42", "unknown widget setting", false),
    ] {
        let yaml = format!(
            "islands: [{{widgets: [demo]}}]\nwidgets: {{demo: {{settings: {{{key}: {value}}}}}}}"
        );
        let public = f.invalid(&yaml, reason);
        let mut report = f.json(&["check", "--runtime-report"], None);
        let fields = report.as_object_mut().unwrap();
        let rejection = fields.remove("rejected").unwrap();
        assert_eq!(rejection["reason"], reason);
        assert_eq!(rejection["site"]["line"], 2);
        assert_eq!(rejection["receivedJson"], value);
        assert_eq!(rejection["instance"], "demo");
        assert_eq!(rejection["key"], key);
        assert_eq!(rejection.get("specJson").is_some(), declared);
        if !declared {
            assert!(!public["error"].as_str().unwrap().contains("received"));
        }
        let message = fields.remove("diagnostic").unwrap();
        assert!(message.as_str().unwrap().contains("pleat.yaml: line 2"));
        assert_eq!(report, public);
    }
}

impl Fixture {
    fn lookup(&self, args: &[&str], code: i32) -> (String, String) {
        let out = Command::new(env!("CARGO_BIN_EXE_pleat"))
            .env_remove("PLEAT_PROFILE")
            .env("HOME", self.root.path())
            .args(args)
            .arg("--config")
            .arg(self.path("pleat.yaml"))
            .output()
            .unwrap();
        assert_eq!(out.status.code(), Some(code), "{out:?}");
        (
            String::from_utf8(out.stdout).unwrap(),
            String::from_utf8(out.stderr).unwrap(),
        )
    }
}

#[test]
fn lookup_checks_definition_defaults_separately_from_instance_overrides() {
    let f = Fixture::new();
    f.write("pleat.yaml", "islands: []");
    f.write("widgets/note.yaml", "icon: N");
    let show = ["widget", "show", "note"];
    let (_, error) = f.lookup(&show, 1);
    assert!(
        error.contains("needs an icon and an action or popup"),
        "{error}"
    );

    f.load("islands: [{widgets: [note]}]\nwidgets: {note: {action: [echo]}}");
    let (detail, warning) = f.lookup(&show, 0);
    assert!(
        detail.contains("Instance · note") && detail.contains("echo"),
        "{detail}"
    );
    assert!(
        warning.contains("default") && warning.contains("action"),
        "{warning}"
    );

    f.write("widgets/note.yaml", "icon: N\npopup: {qml: Missing.qml}");
    f.load("islands: [{widgets: [note]}]\nwidgets: {note: {use: timer}}");
    let (detail, error) = f.lookup(&show, 1);
    assert!(detail.contains("timer"), "{detail}");
    assert!(
        error.contains("Missing.qml") && error.contains("~/widgets/note.yaml"),
        "{error}"
    );
    let rows = f.run("widgets");
    assert_eq!(rows[0]["definition_id"], "timer");
    assert!(
        rows.as_array()
            .unwrap()
            .iter()
            .any(|row| row["id"] == "note" && row["error"].is_string())
    );
}

#[test]
fn a_clock_error_does_not_discard_catalogue_json_or_activity_details() {
    let f = Fixture::new();
    f.write("pleat.yaml", "islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [timer]}}]\nbar: {clock: {interactions: {left: adjust}}}");
    let rows = f.run("widgets");
    assert!(
        rows.as_array()
            .unwrap()
            .iter()
            .any(|r| r["id"] == "timer" && r["activity"] == true)
    );
    let (text, _) = f.lookup(&["widget", "show", "timer"], 0);
    assert!(text.contains("dynamic island"), "{text}");
}

#[test]
fn lookup_groups_multiple_roles_and_keeps_failed_instances() {
    let f = Fixture::new();
    f.write(
        "widgets/counter.yaml",
        "source: timer\nsettings: {n: {type: integer, default: 1, max: 3}}",
    );
    f.write(
        "pleat.yaml",
        r#"
islands:
  - {id: tasks, widgets: [reps, stopwatch]}
  - {id: tools, widgets: [sets]}
  - position: center
    widgets: [bar.clock]
    dynamic: {activities: {left: [sets]}}
widgets:
  reps: {use: counter, settings: {n: 4}, interactions: {left: 'popup:sets'}}
  sets: {use: counter, label: Sets}
  stopwatch: {interactions: {right: 'popup:sets', middle: 'popup:sets'}}
  spare: {use: counter}
"#,
    );
    let (show, _) = f.lookup(&["widget", "show", "counter"], 0);
    let used = show.split_once("Used by").unwrap().1;
    let sets = used
        .lines()
        .filter(|l| l.trim_start().starts_with("sets "))
        .collect::<Vec<_>>();
    assert_eq!(sets.len(), 1, "{used}");
    for part in [
        "tools",
        "left of clock",
        "reps.left",
        "stopwatch.right",
        "stopwatch.middle",
    ] {
        assert!(sets[0].contains(part), "{used}");
    }
    assert!(
        used.lines()
            .any(|l| l.contains("reps") && l.contains("tasks") && l.contains("invalid")),
        "{used}"
    );
    assert!(
        used.lines()
            .any(|l| l.contains("spare") && l.contains("unplaced")),
        "{used}"
    );
    let (text, problem) = f.lookup(&["widget", "show", "reps"], 1);
    assert!(text.contains("counter") && text.contains("tasks"), "{text}");
    assert!(
        problem.contains("at most 3") && problem.contains("~/pleat.yaml"),
        "{problem}"
    );
}

#[test]
fn lookup_keeps_dormant_provenance_without_registering_a_provider() {
    let f = Fixture::new();
    let def = f.write("widgets/counter.yaml", "source: timer\nsettings: {n: {type: integer, default: 1, min: 1, max: 5, step: 2}, unit: {type: choice, default: set, options: {set: Sets, rep: Reps}}}");
    f.write(
        "shared.yaml",
        "widgets:\n  spare:\n    use: counter\n    settings: {n: 3}",
    );
    f.write(
        "desk.yaml",
        "reset: [widgets.spare.settings.n]\nwidgets: {spare: {settings: {unit: rep}}}",
    );
    let snapshot = f.snapshot("imports: [shared.yaml]\nprofiles: {desk: desk.yaml}\nislands: []");
    assert!(!snapshot["watch"].as_array().unwrap().contains(&json!(def)));
    let (show, _) = f.lookup(&["widget", "show", "spare"], 0);
    for part in ["unplaced", "shared.yaml:4", "default"] {
        assert!(show.contains(part), "{show}");
    }
    let (show, _) = f.lookup(&["widgets", "show", "spare", "--profile", "desk"], 0);
    assert!(
        show.contains("default (reset at ~/desk.yaml:1)")
            && show.contains("rep")
            && show.contains("desk.yaml:2"),
        "{show}"
    );
    let (description, _) = f.lookup(&["widget", "show", "counter"], 0);
    assert!(
        description.contains("step 2") && description.contains("rep (Reps)"),
        "{description}"
    );
}

#[test]
fn lookup_diagnoses_only_relationships_involving_the_requested_widget() {
    let f = Fixture::new();
    f.write("widgets/plain.yaml", "icon: P\naction: [echo]");
    f.write("pleat.yaml", "islands: [{widgets: [timer]}, {position: center, widgets: [bar.clock], dynamic: {activities: [battery]}}]\nwidgets: {timer: {interactions: {right: 'popup:plain'}}}");
    let (_, problem) = f.lookup(&["widget", "show", "battery"], 1);
    assert!(
        problem.contains("dynamic activity") && !problem.contains("no popup"),
        "{problem}"
    );
    for id in ["plain", "timer"] {
        let (_, problem) = f.lookup(&["widget", "show", id], 1);
        assert!(
            problem.contains("plain has no popup") && !problem.contains("battery"),
            "{problem}"
        );
    }
    let (_, problem) = f.lookup(&["widget", "show", "stopwatch"], 0);
    assert!(problem.is_empty());
    let (_, problems) = f.lookup(&["widgets"], 0);
    assert!(
        problems.contains("no popup") && problems.contains("dynamic activity"),
        "{problems}"
    );
    f.run("widgets");
}

#[test]
fn catalogue_distinguishes_aliases_shadowed_definitions_and_dormant_instances() {
    let f = Fixture::new();
    f.write(
        "widgets/clock.yaml",
        "source: clock\nmetadata: {name: Wrist, version: '1.2.3'}",
    );
    f.write(
        "pleat.yaml",
        "islands: [{widgets: [clock]}]\nwidgets: {clock: {use: timer}, spare: {use: timer}}",
    );
    let (text, _) = f.lookup(&["widgets"], 0);
    let (instances, definitions) = text.split_once("Local definitions").unwrap();
    assert!(
        instances.contains("clock") && instances.contains("timer") && instances.contains("spare"),
        "{text}"
    );
    assert!(
        definitions.contains("clock")
            && definitions.contains("Wrist")
            && definitions.contains("1.2.3")
            && !definitions.contains("spare"),
        "{text}"
    );
    assert!(!text.contains("widgets/clock.yaml"));
    let rows = f.run("widgets");
    assert_eq!(
        rows.as_array()
            .unwrap()
            .iter()
            .filter(|r| r["id"] == "clock")
            .count(),
        1
    );
    assert_eq!(rows[0]["definition_id"], "timer");
}

#[test]
fn lookup_keeps_reserved_aliases_separate_from_clock_shortcuts() {
    let f = Fixture::new();
    f.load("islands: [{widgets: [timer]}]\nwidgets: {timer: {interactions: {left: 'popup:bar.clock'}}, bar.clock: {use: timer}}");
    let (text, _) = f.lookup(&["widget", "show", "timer"], 0);
    assert!(
        text.contains("bar.clock") && !text.contains("timer.left opens popup"),
        "{text}"
    );
    let (text, _) = f.lookup(&["widgets"], 1);
    assert!(text.contains("invalid widget ID 'bar.clock'"), "{text}");
    f.run("widgets");
}

#[test]
fn lookup_preserves_missing_definition_sites_and_shadowed_symlink_errors() {
    let f = Fixture::new();
    f.write("pleat.yaml", "islands: []\nwidgets:\n  spare: {use: timee}");
    let (text, error) = f.lookup(&["widget", "show", "timee"], 1);
    assert!(
        text.contains("spare")
            && error.contains("line 3")
            && error.contains("Did you mean 'timer'?"),
        "{text}\n{error}"
    );
    f.write(
        "pleat.yaml",
        "islands: [{widgets: [timee]}]\nwidgets: {timee: {use: timer}}",
    );
    symlink("lost.yaml", f.path("widgets/timee.yaml")).unwrap();
    let rows = f.run("widgets");
    let shadow = rows.as_array().unwrap().last().unwrap();
    assert!(
        shadow["error"]
            .as_str()
            .unwrap()
            .contains("Did you mean 'timer'?")
    );
    let (text, error) = f.lookup(&["widget", "show", "timee"], 1);
    assert!(
        text.contains("timer") && error.contains("Unknown definition 'timee'"),
        "{text}\n{error}"
    );
}

#[test]
fn lookup_reports_missing_definition_even_when_the_instance_is_valid() {
    let f = Fixture::new();
    f.write("pleat.yaml", "islands: [{widgets: [timee, note]}]\nwidgets:\n  timee: {use: timer}\n  note: {use: timee}\n  spare: {use: timee}");
    for dangling in [false, true] {
        if dangling {
            symlink("lost.yaml", f.path("widgets/timee.yaml")).unwrap();
        }
        let (text, error) = f.lookup(&["widget", "show", "timee"], 1);
        for part in ["Instance · timee", "timer", "note", "spare"] {
            assert!(text.contains(part), "{text}");
        }
        for part in [
            "line 4: widgets.note.use",
            "line 5: widgets.spare.use",
            "Did you mean 'timer'?",
        ] {
            assert!(error.contains(part), "{error}");
        }
        assert_eq!(
            error.matches("Unknown definition 'timee'").count(),
            2,
            "{error}"
        );
    }
}

#[test]
fn lookup_retains_declarations_when_only_an_override_makes_the_widget_valid() {
    let f = Fixture::new();
    for (defaults, fix, kind) in [
        ("icon: N", "action: [echo]", "Command"),
        (
            "icon: N\npopup: {qml: Missing.qml}",
            "popup: {qml: Fixed.qml}",
            "QML popup",
        ),
    ] {
        f.write("Fixed.qml", "import QtQuick\nItem {}");
        f.write("widgets/note.yaml", &format!("metadata: {{name: Reading Note, version: '1.2.0'}}\n{defaults}\nsettings: {{pages: {{type: integer, default: 2, min: 1, max: 10}}}}"));
        for (name, code) in [("note", 0), ("reader", 1)] {
            f.load(&format!(
                "islands: [{{widgets: [{name}]}}]\nwidgets: {{{name}: {{use: note, {fix}}}}}"
            ));
            let (text, error) = f.lookup(&["widget", "show", "note"], code);
            for part in [
                "Reading Note 1.2.0",
                "widgets/note.yaml",
                kind,
                "pages",
                "integer from 1 to 10",
                "default 2",
                "Used by",
                name,
            ] {
                assert!(text.contains(part), "{part}: {text}");
            }
            assert_eq!(error.contains("Warning:"), code == 0, "{error}");
            assert!(
                error.contains("action") || error.contains("Missing.qml"),
                "{error}"
            );
        }
    }
}

#[test]
fn lookup_scopes_shared_popup_errors_to_the_requested_sender_or_target() {
    let f = Fixture::new();
    f.write(
        "parts.yaml",
        "widgets:\n  timer: {interactions: {right: 'popup:lost'}}",
    );
    f.write("pleat.yaml", "imports: [parts.yaml]\nislands: [{widgets: [timer, stopwatch]}]\nwidgets:\n  stopwatch: {interactions: {middle: 'popup:lost'}}");
    for malformed in [false, true] {
        if malformed {
            f.write("widgets/lost.yaml", "icon: [");
        }
        let primary = f.run("check")["error"].as_str().unwrap().to_owned();
        let first = "parts.yaml: line 2: widgets.timer.interactions.right";
        let second = "pleat.yaml: line 4: widgets.stopwatch.interactions.middle";
        assert!(
            primary.contains(first) && !primary.contains(second),
            "{primary}"
        );
        for (id, timer, stopwatch) in [
            ("timer", true, false),
            ("stopwatch", false, true),
            ("lost", true, true),
        ] {
            let (_, error) = f.lookup(&["widget", "show", id], 1);
            assert_eq!(error.contains(first), timer, "{id}: {error}");
            assert_eq!(error.contains(second), stopwatch, "{id}: {error}");
        }
    }
}

#[test]
fn catalogue_includes_unavailable_saved_overrides_only_in_human_output() {
    let f = Fixture::new();
    f.write(
        "pleat.yaml",
        "islands: []\nwidgets: {spare: {label: Spare}}",
    );
    let (text, error) = f.lookup(&["widgets"], 0);
    assert!(
        text.contains("Unplaced instances")
            && text
                .lines()
                .any(|line| line.trim_start().starts_with("spare ")
                    && line.contains("unplaced, invalid")),
        "{text}"
    );
    assert!(error.contains("Unknown definition 'spare'"), "{error}");
    let (json, error) = f.lookup(&["widgets", "--json"], 0);
    let entries: Vec<Value> = serde_json::from_str(&json).unwrap();
    assert!(entries.iter().all(|row| row["id"] != "spare"));
    assert!(error.is_empty(), "{error}");
}

#[test]
fn catalogue_escapes_control_characters_in_choice_keys_and_labels() {
    let f = Fixture::new();
    f.write("pleat.yaml", "islands: []");
    let spec = json!({"type":"choice", "default":"k", "options":{"k":"K", "a\nb\u{1b}":"A\nB"}});
    f.write(
        "widgets/note.yaml",
        &json!({"source":"timer", "settings":{"unit":spec}}).to_string(),
    );
    let (text, _) = f.lookup(&["widget", "show", "note"], 0);
    assert!(text.contains(r"a\nb\u{1b} (A\nB)"), "{text:?}");
    assert!(!text.contains('\u{1b}') && !text.contains("a\nb"));
    let rows = f.run("widgets");
    let note = rows
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == "note")
        .unwrap();
    assert_eq!(note["setting_definitions"]["unit"], spec);
}

#[test]
fn lookup_keeps_saved_overrides_and_only_validated_settings() {
    let f = Fixture::new();
    f.write(
        "widgets/book.yaml",
        "icon: B\npopup: {qml: Missing.qml}\nsettings: {n: {type: integer, default: 1, max: 5}}",
    );
    for n in [3, 6] {
        let layout = format!(
            "islands: [{{widgets: [reader]}}]
widgets:
  reader: {{use: book, label: Reader, settings: {{n: {n}}}}}"
        );
        f.write("pleat.yaml", &layout);
        let (text, error) = f.lookup(&["widget", "show", "reader"], 1);
        assert!(
            text.contains("Reader") && text.contains("invalid"),
            "{text}"
        );
        if n == 3 {
            assert!(
                text.contains("3 ")
                    && text.contains("~/pleat.yaml:3")
                    && error.contains("Missing.qml"),
                "{text} {error}"
            );
        } else {
            assert!(
                !text.contains("Settings") && error.contains("received 6"),
                "{text} {error}"
            );
        }
    }
}

#[test]
fn lookup_scopes_alias_gestures_and_shortens_each_site() {
    let f = Fixture::new();
    f.write(
        "first.yaml",
        "widgets:\n  timer: {interactions: {right: 'popup:reader'}}",
    );
    for buttons in ["timer, stopwatch", "timer, stopwatch, reader"] {
        let layout = format!(
            "imports: [first.yaml]
islands: [{{widgets: [{buttons}]}}]
widgets:
  stopwatch: {{interactions: {{middle: 'popup:reader'}}}}
  reader: {{use: lost}}"
        );
        f.write("pleat.yaml", &layout);
        for id in ["lost", "reader", "timer", "stopwatch"] {
            let (_, error) = f.lookup(&["widget", "show", id], 1);
            assert!(error.contains("widgets.reader.use"), "{error}");
            assert_eq!(
                error.contains("~/first.yaml: line 2"),
                id != "stopwatch",
                "{error}"
            );
            assert_eq!(
                error.contains("~/pleat.yaml: line 4"),
                id != "timer",
                "{error}"
            );
            assert!(!error.contains(f.root.path().to_str().unwrap()), "{error}");
        }
    }
}

#[test]
fn lookup_reports_equivalent_failures_once_and_distinguishes_different_defaults() {
    let f = Fixture::new();
    f.write(
        "pleat.yaml",
        "islands: [{widgets: [note]}]\nwidgets: {note: {label: Note}}",
    );
    for definition in ["icon: N", "icon: N\npopup: {qml: Missing.qml}"] {
        f.write("widgets/note.yaml", definition);
        let (_, error) = f.lookup(&["widget", "show", "note"], 1);
        assert_eq!(error.matches("pleat:").count(), 1, "{error}");
    }
    f.write(
        "pleat.yaml",
        "islands: [{widgets: [note]}]\nwidgets: {note: {popup: {qml: Other.qml}}}",
    );
    let (_, error) = f.lookup(&["widget", "show", "note"], 1);
    assert!(
        error.contains("Definition defaults")
            && error.contains("Missing.qml")
            && error.contains("Other.qml"),
        "{error}"
    );
}

#[test]
fn lookup_recognises_builtin_clock_without_a_definition_file() {
    let f = Fixture::new();
    for buttons in ["timer", "timer, bar.clock"] {
        let layout = format!(
            "islands: [{{widgets: [{buttons}]}}]
widgets:
  timer:
    interactions: {{right: 'popup:bar.clock'}}"
        );
        f.write("pleat.yaml", &layout);
        let (text, error) = f.lookup(&["widget", "show", "bar.clock"], 0);
        assert!(
            text.contains("bar.clock") && text.contains("timer.right") && error.is_empty(),
            "{text} {error}"
        );
    }
}

#[test]
fn lookup_escapes_identifiers_and_rejected_options_in_both_streams() {
    let f = Fixture::new();
    f.write(
        "pleat.yaml",
        r#"islands: []
widgets: {"a\nb\e[31m": {label: Spare}}"#,
    );
    let (out, err) = f.lookup(&["widgets"], 0);
    for stream in [out, err] {
        assert!(
            stream.contains(r"a\nb") && !stream.contains('\x1b'),
            "{stream:?}"
        );
    }
    let key = "b\nZ\x1b[31m";
    let spec = json!({"type": "choice", "default": "a", "options": {"a": "A", (key): "Other"}});
    f.write(
        "widgets/note.yaml",
        &json!({"source": "timer", "settings": {"unit": spec}}).to_string(),
    );
    f.write(
        "pleat.yaml",
        "islands: [{widgets: [note]}]\nwidgets: {note: {settings: {unit: bad}}}",
    );
    let (out, err) = f.lookup(&["widget", "show", "note"], 1);
    for stream in [out, err] {
        assert!(
            stream.contains(r"b\nZ") && !stream.contains('\x1b'),
            "{stream:?}"
        );
    }
    assert!(f.run("check")["error"].as_str().unwrap().contains(key));
}

#[test]
fn weather_location_and_alerts_are_opt_in() {
    let f = Fixture::new();
    let layout = include_str!("../config/examples/weather.yaml");
    let config = f.load(layout);
    let weather = &config["widgets"][0];
    assert_eq!(weather["source"], "weather");
    assert_eq!(weather["location"]["latitude"], -26.2);
    assert_eq!(weather["interactions"]["left"], "popup");
    f.invalid(&layout.replace("28.04", "181"), "longitude");
    f.invalid(&layout.replace("-26.2", "-91"), "latitude");
    f.invalid(&layout.replace(", longitude: 28.04", ""), "longitude");
    f.invalid(
        &layout.replace("  weather:", "  battery:"),
        "needs a weather widget",
    );
    f.invalid(
        &layout.replace("[media, timer, stopwatch]", "[weather]"),
        "activity",
    );
}

#[test]
fn saved_direct_overrides_and_popup_targets_warn_only_on_human_checks() {
    let f = Fixture::new();
    f.write("pleat.yaml", "islands: []\nwidgets:\n  x: {label: Ghost}\n  y: {use: timer, interactions: {left: 'popup:z'}}");
    for json in [false, true] {
        let mut command = Command::new(env!("CARGO_BIN_EXE_pleat"));
        command
            .env_remove("PLEAT_PROFILE")
            .args(["check", "--config"])
            .arg(f.path("pleat.yaml"));
        if json {
            command.arg("--json");
        }
        let out = command.output().unwrap();
        assert!(out.status.success(), "{out:?}");
        if json {
            assert!(out.stderr.is_empty());
            let value: Value = serde_json::from_slice(&out.stdout).unwrap();
            assert!(value["config"]["widgets"].as_array().unwrap().is_empty());
            assert!(!value["watch"].to_string().contains("/widgets/z"));
        } else {
            let warning = String::from_utf8(out.stderr).unwrap();
            for text in [
                "pleat.yaml:3",
                "missing definition 'x'",
                "pleat.yaml:4",
                "y.left",
                "missing definition 'z'",
            ] {
                assert!(warning.contains(text), "{warning}");
            }
        }
    }
}

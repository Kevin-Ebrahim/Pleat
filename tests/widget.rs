use serde_json::{Value, json};
use std::{
    fs,
    os::unix::fs::symlink,
    path::Path,
    process::{Command, Output},
};

fn run(home: &Path, args: &[&str], ok: bool) -> Output {
    let output = Command::new(env!("CARGO_BIN_EXE_pleat"))
        .current_dir(home)
        .env_clear()
        .env("HOME", home)
        .env("PATH", home)
        .env("PLEAT_PROFILE", "unrelated")
        .arg("widget")
        .args(args)
        .output()
        .unwrap();
    assert_eq!(output.status.success(), ok, "{args:?}: {output:?}");
    output
}

fn check(home: &Path, input: &str, ok: bool) -> Value {
    let output = run(home, &["check", input, "--json"], ok);
    let snapshot: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(snapshot.get("config").is_some(), ok, "{snapshot}");
    snapshot
}

#[test]
fn starters_are_standalone_and_can_be_moved() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir_all(root.join(".config/pleat")).unwrap();
    fs::write(root.join(".config/pleat/pleat.yaml"), "broken: [").unwrap();
    for template in ["command", "popup", "activity"] {
        let path = format!("my widgets/{template}-demo");
        run(root, &["new", &path, "--template", template], true);
        let dir = root.join(&path);
        let manifest = dir.join("widget.yaml");
        let snap = check(root, &path, true);
        assert_eq!(
            snap["config"],
            check(root, manifest.to_str().unwrap(), true)["config"]
        );
        let layout = &snap["config"];
        assert_eq!(layout["islands"].as_array().unwrap().len(), 1);
        let id = format!("{template}-demo");
        let widget = if template == "activity" {
            assert_eq!(layout["islands"][0]["dynamic"]["activities"], json!([id]));
            &layout["auxiliary"][1]
        } else {
            assert_eq!(layout["islands"][0]["widgets"], json!([id]));
            &layout["widgets"][0]
        };
        assert_eq!(widget["id"], id);
        match template {
            "command" => assert_eq!(widget["action"], json!(["notify-send", "Time to read"])),
            "popup" => {
                assert_eq!(widget["interactions"]["left"], "popup");
                assert!(
                    widget["popup"]["qml"]
                        .as_str()
                        .unwrap()
                        .contains("my%20widgets")
                );
            }
            _ => assert_eq!(widget["settings"]["increment"], 1),
        }
        fs::rename(&dir, root.join(template)).unwrap();
        let moved = check(root, template, true);
        assert!(!moved.to_string().contains("my%20widgets"));
        assert!(!moved.to_string().contains("my widgets"));
    }
}

#[test]
fn new_refuses_conflicts_before_publishing_any_files() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    run(root, &["new", "Bad.Name"], false);
    run(root, &["new", "reading", "--json"], false);
    run(root, &["new", "reading", "--config", "other.yaml"], false);
    assert!(root.read_dir().unwrap().next().is_none());
    run(root, &["new", "reading"], true);
    let file = root.join("reading/widget.yaml");
    fs::write(&file, "local changes").unwrap();
    run(root, &["new", "reading", "--template", "activity"], false);
    assert_eq!(fs::read_to_string(file).unwrap(), "local changes");
    assert!(!root.join("reading/Tally.qml").exists());
    fs::write(root.join("flat.yaml"), "source: timer").unwrap();
    run(root, &["new", "flat"], false);
    assert!(!root.join("flat").exists());
    symlink(root.join("missing"), root.join("linked")).unwrap();
    run(root, &["new", "linked"], false);
    assert!(root.join("linked").is_symlink());
    assert!(!root.join("missing").exists());
    assert_eq!(root.read_dir().unwrap().count(), 3);
}

#[test]
fn check_resolves_helpers_without_executing_anything() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let package = root.join("audio");
    fs::create_dir(&package).unwrap();
    let file = package.join("widget.yaml");
    let script = package.join("read");
    fs::write(&file, "icon: R\naction: [./read, marker]").unwrap();
    let failed = check(root, "audio", false);
    assert!(
        failed["error"]
            .as_str()
            .unwrap()
            .contains("expected an executable")
    );
    assert!(failed["watch"].as_array().unwrap().contains(&json!(script)));
    symlink("/usr/bin/touch", &script).unwrap();
    let result = check(root, "audio", true);
    assert_eq!(
        result["config"]["widgets"][0]["action"],
        json!([script, "marker"])
    );
    assert!(!root.join("marker").exists());
    fs::write(&file, "icon: X\npopup: {qml: Missing.qml}").unwrap();
    let failed = check(root, "audio", false);
    assert!(
        failed["error"]
            .as_str()
            .unwrap()
            .contains("widget.yaml: line 2")
    );
    assert!(
        failed["watch"]
            .as_array()
            .unwrap()
            .contains(&json!(package.join("Missing.qml")))
    );
    fs::write(root.join("audio.yaml"), "source: timer").unwrap();
    assert_eq!(
        check(root, "audio.yaml", true)["config"]["widgets"][0]["source"],
        "timer"
    );
    fs::write(
        &file,
        "icon: R\naction: [echo]\ninteractions: {left: 'popup:timer'}",
    )
    .unwrap();
    let error = check(root, "audio", false);
    assert!(
        error["error"]
            .as_str()
            .unwrap()
            .contains("needs another widget 'timer'")
    );
}

#[test]
fn command_activity_keeps_a_button_and_checks_its_popup_targets() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let path = root.join("memory.yaml");
    let body = r#"icon: M
status: [echo, '{"enabled":false}']
action: [start]
activity: {field: used}"#;
    fs::write(&path, body).unwrap();
    let config = &check(root, "memory.yaml", true)["config"];
    assert_eq!(
        config["islands"][0]["dynamic"]["activities"],
        json!(["memory"])
    );
    assert_eq!(config["islands"][1]["widgets"], json!(["memory"]));
    assert_eq!(config["widgets"][0]["interactions"]["left"], "action");
    fs::write(
        path,
        format!("{body}\ninteractions: {{left: 'popup:missing'}}"),
    )
    .unwrap();
    let error = check(root, "memory.yaml", false);
    assert!(
        error["error"]
            .as_str()
            .unwrap()
            .contains("needs another widget 'missing'")
    );
}

#[test]
fn widget_yaml_in_the_library_is_flat_unless_given_the_directory() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir(root.join("widgets")).unwrap();
    fs::write(root.join("widgets/widget.yaml"), "icon: X\naction: [./run]").unwrap();
    let snap = check(root, "widgets/widget.yaml", true);
    let widget = &snap["config"]["widgets"][0];
    assert_eq!(widget["id"], "widget");
    assert_eq!(widget["action"], json!(["./run"]));
    symlink("/usr/bin/true", root.join("widgets/run")).unwrap();
    let package = check(root, "widgets", true);
    assert_eq!(package["config"]["widgets"][0]["id"], "widgets");
    assert_eq!(
        package["config"]["widgets"][0]["action"],
        json!([root.join("widgets/run")])
    );
}

#[test]
fn new_validates_starters_without_reading_the_desktop_theme() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let theme = root.join(".local/state/omarchy/current/theme");
    fs::create_dir_all(&theme).unwrap();
    fs::write(theme.join("colors.toml"), "accent = [").unwrap();
    run(root, &["new", "reading"], true);
    assert!(root.join("reading/widget.yaml").is_file());
    assert!(
        check(root, "reading", false)["error"]
            .as_str()
            .unwrap()
            .contains("colors.toml")
    );
}

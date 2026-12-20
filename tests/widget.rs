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
        let created = run(root, &["new", &path, "--template", template], true);
        let message = String::from_utf8(created.stdout).unwrap();
        assert!(message.contains(&format!("pleat widget preview ~/'{path}'")));
        assert!(message.contains("widget.yaml"));
        assert_eq!(message.contains("Panel.qml"), template == "popup");
        assert_eq!(message.contains("Tally.qml"), template == "activity");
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
    let existing = run(root, &["new", "reading", "--template", "activity"], false);
    assert!(String::from_utf8_lossy(&existing.stderr).contains("pleat widget preview ~/reading"));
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
    let checked = String::from_utf8(run(root, &["check", "audio"], true).stdout).unwrap();
    assert!(
        checked.contains("marker") && checked.contains("have not run"),
        "{checked}"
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

fn reject(home: &Path, args: &[&str], message: &str) {
    let out = run(home, args, false);
    let error = String::from_utf8_lossy(&out.stderr);
    assert!(
        error.contains(message),
        "expected {message} for {args:?}: {error}"
    );
}

#[test]
fn managed_packages_are_copied_and_available_before_init() {
    use std::os::unix::fs::{MetadataExt, PermissionsExt};
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let source = root.join("a folder/reader");
    let target = root.join(".config/pleat/widgets/book");
    fs::create_dir_all(source.join(".git")).unwrap();
    fs::write(source.join(".git/config"), "not part of the widget").unwrap();
    fs::write(source.join("widget.yaml"), "icon: R\naction: [./open]").unwrap();
    fs::write(source.join("open"), "#!/bin/sh\ntouch marker").unwrap();
    fs::set_permissions(source.join("open"), fs::Permissions::from_mode(0o700)).unwrap();
    run(
        root,
        &["install", "a folder/reader", "--as", "book", "--dry-run"],
        true,
    );
    assert!(!root.join(".config").exists());
    run(
        root,
        &["install", "a folder/reader/widget.yaml", "--as", "book"],
        true,
    );
    assert!(!target.join(".git").exists());
    assert_eq!(
        target.join("open").metadata().unwrap().mode() & 0o777,
        0o700
    );
    assert!(!root.join(".config/pleat/pleat.yaml").exists());
    assert!(!root.join("marker").exists());
    let out = Command::new(env!("CARGO_BIN_EXE_pleat"))
        .env_clear()
        .env("HOME", root)
        .args(["widgets", "--json"])
        .output()
        .unwrap();
    let rows: Value = serde_json::from_slice(&out.stdout).unwrap();
    let book = rows
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["id"] == "book")
        .unwrap();
    assert_eq!(book["placed"], false);
    assert_eq!(book["settings"]["action"], json!([target.join("open")]));
    let installed = || -> Value {
        serde_json::from_slice(&run(root, &["list", "--json"], true).stdout).unwrap()
    };
    assert_eq!(installed()[0]["source"], json!(source));
    let inode = target.metadata().unwrap().ino();
    run(root, &["update", "book"], true);
    assert_eq!(target.metadata().unwrap().ino(), inode);
    fs::write(source.join("open"), "#!/bin/sh\necho two").unwrap();
    run(root, &["update", "book", "--dry-run"], true);
    assert_eq!(target.metadata().unwrap().ino(), inode);
    run(root, &["update", "book"], true);
    assert_eq!(
        fs::read_to_string(target.join("open")).unwrap(),
        "#!/bin/sh\necho two"
    );
    assert_eq!(installed()[0]["modified"], false);
    fs::write(target.join("open"), "edited").unwrap();
    assert_eq!(installed()[0]["modified"], true);
    let moved = root.join("renamed");
    fs::rename(&source, &moved).unwrap();
    reject(root, &["update", "book"], "local changes");
    fs::rename(&moved, &source).unwrap();
    symlink("open", target.join("link")).unwrap();
    reject(
        root,
        &["update", "book", "--dry-run"],
        "Copy your edits elsewhere",
    );
    fs::remove_file(target.join("link")).unwrap();
    reject(root, &["remove", "book"], "local changes");
    fs::write(target.join("open"), "#!/bin/sh\necho two").unwrap();
    run(root, &["remove", "book", "--dry-run"], true);
    assert!(target.is_dir());
    run(root, &["remove", "book"], true);
    assert_eq!(installed(), json!([]));
    assert!(source.join("open").is_file());
    assert!(!target.exists());
}

#[test]
fn package_popup_targets_use_the_destination_catalogue() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let manifest = root.join("shortcut/widget.yaml");
    let shortcut = |id: &str| {
        fs::write(
            &manifest,
            format!("icon: S\naction: [echo]\ninteractions: {{left: 'popup:{id}'}}"),
        )
        .unwrap()
    };
    fs::create_dir(root.join("shortcut")).unwrap();
    shortcut("timer");
    run(root, &["install", "shortcut", "--dry-run"], true);
    assert!(!root.join(".config").exists());
    shortcut("plain");
    let personal = root.join(".config/pleat/widgets");
    fs::create_dir_all(&personal).unwrap();
    fs::write(personal.join("plain.yaml"), "icon: P\naction: [echo]").unwrap();
    reject(root, &["install", "shortcut"], "plain has no popup");
    shortcut("timer");
    fs::write(
        root.join("pleat.yaml"),
        "islands: [{widgets: [shortcut]}]\nwidgets: {countdown: {use: timer}}",
    )
    .unwrap();
    run(
        root,
        &["install", "shortcut", "--config", "pleat.yaml"],
        true,
    );
    let update = ["update", "shortcut", "--config", "pleat.yaml"];
    shortcut("countdown");
    run(root, &update, true);
    fs::write(root.join("widgets/plain.yaml"), "icon: P\naction: [echo]").unwrap();
    shortcut("plain");
    reject(root, &update, "plain has no popup");
    shortcut("missing");
    reject(root, &update, "no definition");
}

#[test]
fn unplaced_updates_check_popup_targets_before_replacing_the_package() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let layout = root.join("pleat.yaml");
    let manifest = root.join("shortcut/widget.yaml");
    let original = "icon: S\naction: [echo]\ninteractions: {left: 'popup:countdown'}";
    let setup = "islands: []\nwidgets: {countdown: {use: timer}}";
    fs::write(&layout, setup).unwrap();
    fs::create_dir(root.join("shortcut")).unwrap();
    fs::write(&manifest, original).unwrap();
    run(
        root,
        &["install", "shortcut", "--config", "pleat.yaml"],
        true,
    );
    fs::write(root.join("widgets/plain.yaml"), "icon: P\naction: [echo]").unwrap();
    fs::write(&manifest, original.replace("countdown", "plain")).unwrap();
    let update = ["update", "shortcut", "--config", "pleat.yaml", "--dry-run"];
    reject(root, &update, "plain has no popup");
    reject(root, &update[..4], "plain has no popup");
    assert_eq!(
        fs::read_to_string(root.join("widgets/shortcut/widget.yaml")).unwrap(),
        original
    );

    fs::write(&manifest, original.replace("icon: S", "icon: T")).unwrap();
    fs::write(
        &layout,
        "islands: []
widgets:
  countdown: {use: timer}
  other: {use: shortcut, interactions: {left: 'popup:plain'}}",
    )
    .unwrap();
    reject(root, &update, "plain has no popup");
    fs::write(&layout, setup).unwrap();
    run(root, &update[..4], true);
}

#[test]
fn shortcut_updates_resolve_popups_in_the_profile_that_places_them() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    fs::write(
        root.join("pleat.yaml"),
        "islands: []\nprofiles: {work: work.yaml}",
    )
    .unwrap();
    let work = root.join("work.yaml");
    let setup = "islands: [{widgets: [shortcut]}]\nwidgets: {journal: {use: timer}}";
    fs::write(&work, setup).unwrap();
    fs::create_dir(root.join("shortcut")).unwrap();
    let manifest = root.join("shortcut/widget.yaml");
    let original = "icon: S\naction: [echo]\ninteractions: {left: 'popup:journal'}";
    fs::write(&manifest, original).unwrap();
    run(
        root,
        &["install", "shortcut", "--config", "pleat.yaml"],
        true,
    );
    let update = ["update", "shortcut", "--config", "pleat.yaml", "--dry-run"];
    let revised = original.replace("icon: S", "icon: T");
    fs::write(&manifest, &revised).unwrap();
    run(root, &update, true);
    run(root, &update[..4], true);
    let installed = root.join("widgets/shortcut/widget.yaml");
    assert_eq!(fs::read_to_string(&installed).unwrap(), revised);

    fs::write(
        &work,
        "islands: [{widgets: [button]}]\nwidgets: {button: {use: shortcut}, journal: {use: timer}}",
    )
    .unwrap();
    fs::write(&manifest, original).unwrap();
    run(root, &update, true);
    fs::write(&manifest, original.replace("journal", "missing")).unwrap();
    reject(root, &update, "profile work");
    reject(root, &update[..4], "popup target 'missing'");
    assert_eq!(fs::read_to_string(installed).unwrap(), revised);
}

#[test]
fn reserved_overrides_protect_saved_aliases_but_cannot_supply_shortcuts() {
    for name in ["bar.clock", "bar.workspaces"] {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let layout = root.join("pleat.yaml");
        let source = root.join("note/widget.yaml");
        fs::create_dir(root.join("note")).unwrap();
        fs::write(&source, "icon: N\npopup: {}").unwrap();
        fs::write(&layout, "islands: []").unwrap();
        run(root, &["install", "note", "--config", "pleat.yaml"], true);
        let remove = ["remove", "note", "--config", "pleat.yaml", "--dry-run"];
        for islands in ["[]", "[{widgets: [timer]}]"] {
            fs::write(
                &layout,
                format!(
                    "islands: {islands}
widgets:
  {name}: {{use: note}}
  timer: {{interactions: {{right: 'popup:bar.clock'}}}}"
                ),
            )
            .unwrap();
            reject(root, &remove, "still in use");
            reject(root, &remove[..4], "still in use");
        }
        assert!(root.join("widgets/note/widget.yaml").is_file());
        fs::write(
            &layout,
            format!("islands: []\nwidgets: {{{name}: {{interactions: {{left: 'popup:note'}}}}}}"),
        )
        .unwrap();
        fs::write(&source, "icon: N\naction: [echo]").unwrap();
        let update = ["update", "note", "--config", "pleat.yaml", "--dry-run"];
        for args in [&update, &remove] {
            run(root, args, true);
            run(root, &args[..4], true);
        }
        assert!(!root.join("widgets/note").exists());
    }
}

#[test]
fn unplaced_shortcuts_keep_their_popup_when_the_target_changes() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let layout = root.join("pleat.yaml");
    let original = "icon: N\npopup: {}";
    fs::create_dir(root.join("note")).unwrap();
    fs::write(root.join("note/widget.yaml"), original).unwrap();
    fs::write(
        &layout,
        "islands: []\nwidgets: {shortcut: {use: timer, interactions: {left: 'popup:note'}}}",
    )
    .unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    fs::write(root.join("note/widget.yaml"), "icon: N\naction: [echo]").unwrap();
    for (operation, error) in [("update", "note has no popup"), ("remove", "still in use")] {
        let args = [operation, "note", "--config", "pleat.yaml", "--dry-run"];
        reject(root, &args, error);
        reject(root, &args[..4], error);
    }
    for (name, referring) in [
        ("shortcut", "use: timer, settings: {nonexistent: 1}"),
        ("shortcut", "use: missing"),
        ("BadName", "use: timer"),
    ] {
        fs::write(
            &layout,
            format!("islands: []\nwidgets: {{{name}: {{{referring}, interactions: {{right: 'popup:note'}}}}}}"),
        )
        .unwrap();
        let args = ["remove", "note", "--config", "pleat.yaml", "--dry-run"];
        reject(root, &args, "still in use");
        reject(root, &args[..4], "still in use");
    }
    assert_eq!(
        fs::read_to_string(root.join("widgets/note/widget.yaml")).unwrap(),
        original
    );

    fs::write(&layout, "islands: []\nprofiles: {work: work.yaml}").unwrap();
    fs::write(
        root.join("work.yaml"),
        "widgets:
  journal: {use: note}
  shortcut: {use: timer, interactions: {left: 'popup:journal'}}",
    )
    .unwrap();
    let update = ["update", "note", "--config", "pleat.yaml"];
    reject(root, &update, "journal has no popup");

    fs::write(root.join("widgets/broken.yaml"), "icon: [").unwrap();
    fs::write(
        root.join("work.yaml"),
        "widgets: {shortcut: {use: timer, interactions: {left: 'popup:unrelated'}}}",
    )
    .unwrap();
    run(root, &update, true);
    run(root, &["remove", "note", "--config", "pleat.yaml"], true);
}

#[test]
fn installed_shortcuts_protect_their_popup_before_init() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "note", "--template", "popup"], true);
    run(root, &["install", "note"], true);
    fs::create_dir(root.join("shortcut")).unwrap();
    fs::write(
        root.join("shortcut/widget.yaml"),
        "source: timer\ninteractions: {right: 'popup:note'}",
    )
    .unwrap();
    run(root, &["install", "shortcut"], true);
    fs::write(root.join("note/widget.yaml"), "icon: N\naction: [echo]").unwrap();
    reject(root, &["update", "note"], "note has no popup");
    reject(root, &["remove", "note"], "still in use");
    assert!(!root.join(".config/pleat/pleat.yaml").exists());
    run(root, &["remove", "shortcut"], true);
    run(root, &["remove", "note"], true);
}

#[test]
fn feedback_waits_only_for_missing_placed_packages() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let layout = root.join("pleat.yaml");
    let setup = "islands:
  - {position: center, widgets: [bar.clock], dynamic: {activities: [timer], feedback: [sound, light]}}
  - {widgets: [sound, light]}";
    fs::write(&layout, setup).unwrap();
    fs::create_dir(root.join("sound")).unwrap();
    fs::create_dir(root.join("light")).unwrap();
    fs::write(root.join("sound/widget.yaml"), "source: audio").unwrap();
    run(root, &["install", "sound", "--config", "pleat.yaml"], true);
    let install = ["install", "light", "--config", "pleat.yaml"];
    fs::write(root.join("light/widget.yaml"), "source: timer").unwrap();
    reject(root, &install, "dynamic feedback light");
    fs::write(root.join("light/widget.yaml"), "source: brightness").unwrap();
    fs::write(
        &layout,
        setup.replace("widgets: [sound, light]", "widgets: [sound]"),
    )
    .unwrap();
    reject(root, &install, "dynamic feedback light");
    fs::write(&layout, setup).unwrap();
    run(root, &install, true);
}

#[test]
fn updates_preserve_direct_settings_for_unplaced_widgets() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "counter", "--template", "activity"], true);
    fs::write(
        root.join("pleat.yaml"),
        "islands: []\nwidgets: {counter: {settings: {increment: 7}}}",
    )
    .unwrap();
    run(
        root,
        &["install", "counter", "--config", "pleat.yaml"],
        true,
    );
    let source = root.join("counter/widget.yaml");
    let original = fs::read_to_string(&source).unwrap();
    fs::write(&source, original.replace("max: 10", "max: 6")).unwrap();
    reject(
        root,
        &["update", "counter", "--config", "pleat.yaml"],
        "widgets.counter.settings.increment",
    );
    assert_eq!(
        fs::read_to_string(root.join("widgets/counter/widget.yaml")).unwrap(),
        original
    );
}

#[test]
fn nested_destinations_are_rejected_before_staging() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "reading"], true);
    symlink("reading", root.join("linked")).unwrap();
    for config in ["reading/pleat.yaml", "linked/subdir/pleat.yaml"] {
        let args = ["install", "reading", "--config", config, "--dry-run"];
        reject(root, &args, "inside its source folder");
        reject(root, &args[..4], "inside its source folder");
        assert!(!root.join("reading/widgets").exists());
        assert!(!root.join("reading/subdir").exists());
    }
}

#[test]
fn a_shared_layout_can_be_restored_one_package_at_a_time() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "first"], true);
    run(root, &["new", "second"], true);
    let layout = root.join("pleat.yaml");
    let setup = "islands: [{widgets: [first, second]}]";
    let install = ["install", "second", "--config", "pleat.yaml"];
    fs::write(&layout, "islands: []\nwidgets: {second: {use: timer}}").unwrap();
    reject(root, &install, "named instance");
    fs::write(
        &layout,
        format!("{setup}\nwidgets: {{second: {{settings: {{typo: true}}}}}}"),
    )
    .unwrap();
    reject(root, &install, "typo");
    assert!(!root.join("widgets/second").exists());
    fs::write(&layout, setup).unwrap();
    let output = run(root, &install, true);
    assert!(String::from_utf8_lossy(&output.stderr).contains("first"));
    run(root, &["install", "first", "--config", "pleat.yaml"], true);
    for id in ["first", "second"] {
        assert!(root.join("widgets").join(id).join("widget.yaml").is_file());
    }
    assert_eq!(fs::read_to_string(layout).unwrap(), setup);
}

#[test]
fn profile_settings_and_references_are_checked_before_publication() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let layout = root.join("setup/pleat.yaml");
    let source = root.join("counter/widget.yaml");
    let target = root.join("setup/widgets/counter");
    fs::create_dir_all(root.join("setup")).unwrap();
    let setup = "profiles: {work: work.yaml, remote: missing.yaml}\nislands: []";
    fs::write(&layout, setup).unwrap();
    fs::write(root.join("setup/work.yaml"),"islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [reps]}}]\nwidgets: {reps: {use: counter, settings: {increment: 7}}}").unwrap();
    run(root, &["new", "counter", "--template", "activity"], true);
    run(
        root,
        &["install", "counter", "--config", "setup/pleat.yaml"],
        true,
    );
    assert!(!root.join(".config").exists());
    let original = fs::read_to_string(&source).unwrap();
    let update = ["update", "counter", "--config", "setup/pleat.yaml"];
    let remove = ["remove", "counter", "--config", "setup/pleat.yaml"];
    fs::write(&source, original.replace("max: 10", "max: 6")).unwrap();
    reject(root, &update, "work.yaml");
    assert_eq!(
        fs::read_to_string(target.join("widget.yaml")).unwrap(),
        original
    );
    let blocked = String::from_utf8(run(root, &remove, false).stderr).unwrap();
    for text in [
        "still in use",
        "Skipped unavailable profile 'remote'",
        "work.yaml",
        "setup/pleat.yaml",
    ] {
        assert!(blocked.contains(text), "{blocked}");
    }
    assert_eq!(fs::read_to_string(&layout).unwrap(), setup);
    fs::write(&source, "bad: [").unwrap();
    reject(root, &update, "invalid package");
    assert_eq!(
        fs::read_to_string(target.join("widget.yaml")).unwrap(),
        original
    );
    fs::write(
        root.join("setup/work.yaml"),
        "bar: {clock: {interactions: {left: 'popup:counter'}}}",
    )
    .unwrap();
    reject(root, &remove, "still in use");
    fs::write(root.join("setup/work.yaml"), "{}").unwrap();
    run(root, &remove, true);
    assert!(!target.exists());
}

#[test]
fn distribution_refuses_unowned_packages_collisions_links_and_unsafe_ids() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let dir = root.join(".config/pleat/widgets");
    fs::create_dir_all(&dir).unwrap();
    run(root, &["new", "reading"], true);
    fs::write(dir.join("mine.yaml"), "source: timer").unwrap();
    reject(
        root,
        &["install", "reading", "--as", "mine"],
        "already defines",
    );
    reject(root, &["install", "reading", "--as", "audio"], "bundled");
    reject(
        root,
        &["install", "reading", "--as", "../bad"],
        "invalid widget ID",
    );
    reject(root, &["remove", ".."], "invalid widget ID");
    reject(root, &["update", "/"], "invalid widget ID");
    symlink(root.join("reading"), dir.join("linked")).unwrap();
    reject(
        root,
        &["install", "reading", "--as", "linked"],
        "already exists",
    );
    reject(root, &["remove", "linked"], "not a managed widget");
    fs::create_dir(dir.join("local")).unwrap();
    reject(root, &["update", "local"], "not a managed widget");
    reject(root, &["remove", "local"], "not a managed widget");
    symlink("widget.yaml", root.join("reading/hidden")).unwrap();
    reject(root, &["install", "reading"], "regular file");
    assert!(!dir.join("reading").exists());
    assert!(dir.join("linked").is_symlink());
    assert!(dir.join("local").exists());
    assert_eq!(
        fs::read_to_string(dir.join("mine.yaml")).unwrap(),
        "source: timer"
    );
    reject(
        root,
        &["install", "https://private@example.org/foo.git"],
        "without credentials",
    );
    reject(root, &["install", "http://example.org/foo"], "HTTPS");
}

#[test]
fn git_packages_track_the_selected_ref_and_survive_failed_updates() {
    use std::os::unix::fs::PermissionsExt;
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "remote"], true);
    let repo = root.join("remote");
    let git = |args: &[&str]| {
        let out = Command::new("git")
            .current_dir(&repo)
            .env_clear()
            .env("HOME", root)
            .env("PATH", "/usr/bin:/bin")
            .args([
                "-c",
                "user.name=Tester",
                "-c",
                "user.email=test@example.invalid",
                "-c",
                "core.hooksPath=/dev/null",
            ])
            .args(args)
            .output()
            .unwrap();
        assert!(out.status.success(), "{out:?}");
        String::from_utf8(out.stdout).unwrap().trim().to_owned()
    };
    git(&["init", "-b", "main"]);
    git(&["add", "widget.yaml"]);
    git(&["commit", "-m", "first"]);
    git(&["tag", "v1"]);
    let first = git(&["rev-parse", "HEAD"]);
    // Only redirect transport. Real Git handles cloning, tags and branch updates.
    let wrapper = root.join("git");
    fs::write(
        &wrapper,
        r#"#!/bin/sh
test "$GIT_ALLOW_PROTOCOL" = https || exit 1
export GIT_ALLOW_PROTOCOL=file PATH=/usr/bin:/bin
exec git -c "url.file://$HOME/remote.insteadOf=https://example.invalid/reading.git" "$@"
"#,
    )
    .unwrap();
    fs::set_permissions(wrapper, fs::Permissions::from_mode(0o755)).unwrap();
    let default = run(
        root,
        &[
            "install",
            "https://example.invalid/reading.git",
            "--dry-run",
        ],
        true,
    );
    let output = String::from_utf8(default.stdout).unwrap();
    assert!(
        output
            .lines()
            .any(|line| line.trim_start().starts_with("Ref ") && line.ends_with("HEAD")),
        "{output}"
    );
    run(
        root,
        &[
            "install",
            "https://example.invalid/reading.git",
            "--ref",
            "v1",
        ],
        true,
    );
    let target = root.join(".config/pleat/widgets/reading");
    assert!(!target.join(".git").exists());
    let list = || -> Value {
        serde_json::from_slice(&run(root, &["list", "--json"], true).stdout).unwrap()
    };
    assert_eq!(list()[0]["revision"], first);
    let shown = run(root, &["show", "reading", "--profile", "base"], true);
    let shown = String::from_utf8(shown.stdout).unwrap();
    for expected in [
        "https://example.invalid/reading.git",
        "Ref          v1",
        &first,
        "Local edits  no",
        "widget.yaml",
    ] {
        assert!(shown.contains(expected), "{shown}");
    }

    fs::write(repo.join("widget.yaml"), "icon: B\naction: [echo]").unwrap();
    git(&["commit", "-am", "second"]);
    let second = git(&["rev-parse", "HEAD"]);
    run(root, &["update", "reading"], true);
    assert_eq!(list()[0]["revision"], first);
    let dry = run(
        root,
        &["update", "reading", "--ref", "main", "--dry-run"],
        true,
    );
    let summary = String::from_utf8(dry.stdout).unwrap();
    assert!(
        summary.contains("v1 → main") && summary.contains(&format!("{first} → {second}")),
        "{summary}"
    );
    assert!(String::from_utf8_lossy(&dry.stderr).contains("Fetching"));
    assert_eq!(list()[0]["ref"], "v1");
    run(root, &["update", "reading", "--ref", "main"], true);
    assert_eq!(list()[0]["revision"], second);
    assert_eq!(list()[0]["ref"], "main");
    fs::write(repo.join("widget.yaml"), "icon: N\naction: [./oops]").unwrap();
    git(&["commit", "-am", "broken helper"]);
    let error =
        String::from_utf8(run(root, &["update", "reading", "--dry-run"], false).stderr).unwrap();
    for file in ["widget.yaml", "oops"] {
        assert!(
            error.contains(&format!("https://example.invalid/reading.git@main/{file}")),
            "{error}"
        );
    }
    assert!(!error.contains(".tmp"), "{error}");
    reject(
        root,
        &["update", "reading", "--ref", "missing"],
        "could not fetch",
    );
    assert_eq!(list()[0]["revision"], second);
    assert_eq!(
        fs::read_to_string(target.join("widget.yaml")).unwrap(),
        "icon: B\naction: [echo]"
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

#[test]
fn plan_reports_permission_changes_and_all_incoming_gestures() {
    use std::os::unix::fs::PermissionsExt;
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "memo", "--template", "popup"], true);
    fs::create_dir(root.join("memo/old-empty")).unwrap();
    let helper = root.join("memo/copy");
    fs::write(&helper, "hello").unwrap();
    fs::set_permissions(&helper, fs::Permissions::from_mode(0o644)).unwrap();
    fs::write(root.join("layout.yaml"),"islands: []\nprofiles: {work: work.yaml}\nwidgets: {shortcut: {use: timer, interactions: {left: 'popup:memo', right: 'popup:memo'}}}").unwrap();
    fs::write(root.join("work.yaml"), "islands: [{widgets: [memo]}]").unwrap();
    run(root, &["install", "memo", "--config", "layout.yaml"], true);
    let receipt = root.join("widgets/memo/.pleat-install.json");
    let before = fs::read(&receipt).unwrap();
    fs::rename(root.join("memo/old-empty"), root.join("memo/new-empty")).unwrap();
    fs::set_permissions(&helper, fs::Permissions::from_mode(0o755)).unwrap();
    let args = ["update", "memo", "--config", "layout.yaml", "--dry-run"];
    let plan = String::from_utf8(run(root, &args, true).stdout).unwrap();
    assert_eq!(before, fs::read(&receipt).unwrap());
    let applied = String::from_utf8(run(root, &args[..4], true).stdout).unwrap();
    for text in [
        "Changed",
        "copy  executable",
        "0644 → 0755",
        "new-empty/",
        "old-empty/",
        "shortcut.left",
        "shortcut.right",
        "work",
    ] {
        assert!(
            plan.contains(text) && applied.contains(text),
            "{plan}\n{applied}"
        );
    }
    let blocked =
        String::from_utf8(run(root, &["remove", "memo", "--config", "layout.yaml"], false).stderr)
            .unwrap();
    for text in [
        "shortcut.left",
        "shortcut.right",
        "work.yaml:1",
        "profile work",
    ] {
        assert!(blocked.contains(text), "{blocked}");
    }
    assert!(receipt.exists());
}

#[test]
fn numeric_arguments_match_yaml_at_inclusive_bounds_and_in_commands() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    for literal in ["1e-23", "1e-25", "+3", "03", ".5", "9007199254740993"] {
        let spec = format!("type: number, default: {literal}, min: {literal}, max: {literal}");
        fs::write(
            root.join("decimal.yaml"),
            format!("icon: N\naction: [echo, '{{settings.n}}']\nsettings: {{n: {{{spec}}}}}"),
        )
        .unwrap();
        let original = check(root, "decimal.yaml", true);
        let applied = run(
            root,
            &[
                "check",
                "decimal.yaml",
                "--set",
                &format!("n={literal}"),
                "--json",
            ],
            true,
        );
        assert_eq!(
            serde_json::from_slice::<Value>(&applied.stdout).unwrap(),
            original,
            "{literal}"
        );
    }
}

#[test]
fn invalid_command_arguments_retain_the_temporary_value_and_declaration() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::write(
        root.join("demo.yaml"),
        r#"icon: Q
action: [echo, '{settings.text}']
slider: {field: level, min: 0, max: 100, set: [echo, '{settings.text}', '{value}']}
settings:
  text: {type: string, default: greeting}
"#,
    )
    .unwrap();
    for (raw, reason, location) in [
        ("", "empty command argument", "demo.action[1]"),
        (
            "{value}",
            "conflicts with the {value} placeholder",
            "demo.slider.set[1]",
        ),
    ] {
        let out = run(
            root,
            &["check", "demo.yaml", "--set", &format!("text={raw}")],
            false,
        );
        let error = String::from_utf8(out.stderr).unwrap();
        for text in [
            &format!("demo.text received {raw:?}"),
            reason,
            location,
            "default greeting",
            "5 │   text:",
        ] {
            assert!(error.contains(text), "{error}");
        }
    }
}

#[test]
fn temporary_arguments_use_declared_types_and_validate_every_occurrence() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let yaml = r#"icon: X
action: [echo, '{settings.count}', '{settings.text}']
settings:
  count:
    type: integer
    default: 1
    min: 1
    max: 5
    step: 2
  scale: {type: number, default: 1, max: 9007199254740993}
  enabled: {type: boolean, default: false}
  text: {type: string, default: foo}
  mode: {type: choice, default: x, options: {x: Normal, "true": Literal}}
"#;
    fs::write(root.join("demo.yaml"), yaml).unwrap();
    let args = [
        "check",
        "demo.yaml",
        "--set=count=3",
        "--set",
        "count=5.0",
        "--set=text=007=a",
        "--set=scale=9007199254740993",
        "--set=enabled=true",
        "--set=mode=true",
    ];
    let out = run(root, &[&args[..], &["--json"]].concat(), true);
    let snapshot: Value = serde_json::from_slice(&out.stdout).unwrap();
    let widget = &snapshot["config"]["widgets"][0];
    assert_eq!(widget["action"], json!(["echo", "5", "007=a"]));
    assert_eq!(
        widget["settings"],
        json!({"count":5, "text":"007=a", "scale":9007199254740993u64, "enabled":true,"mode":"true"})
    );
    assert!(snapshot.get("diagnostic").is_none());
    let text = String::from_utf8(run(root, &args, true).stdout).unwrap();
    assert_eq!(text.matches("temporary override").count(), 5, "{text}");
    assert!(text.contains("5    temporary override"), "{text}");
    for (arg, reason) in [
        ("count=2", "step 2 starting at 1"),
        ("count=2147483648", "32-bit integer"),
        ("scale=9007199254740994", "at most 9007199254740993"),
        ("enabled=1", "expected true or false"),
        ("mode=missing", "true (Literal)"),
        ("text", "use --set key=value"),
        ("=value", "use --set key=value"),
        (
            "removed=abc",
            "Unknown setting 'removed' (received \"abc\")",
        ),
    ] {
        reject(
            root,
            &["check", "demo.yaml", "--set", arg, "--set=count=3"],
            reason,
        );
    }
    let report = run(
        root,
        &[
            "check",
            "demo.yaml",
            "--set=count=7",
            "--json",
            "--runtime-report",
        ],
        false,
    );
    let report: Value = serde_json::from_slice(&report.stdout).unwrap();
    let diagnostic = report["diagnostic"].as_str().unwrap();
    for text in ["count received 7", "must be at most 5", "default 1"] {
        assert!(diagnostic.contains(text), "{diagnostic}");
    }
    assert_eq!(
        report["excerpt"],
        json!({"file":root.join("demo.yaml"),"line":8,"text":"    max: 5"})
    );
    assert_eq!(fs::read_to_string(root.join("demo.yaml")).unwrap(), yaml);
    assert_eq!(
        check(root, "demo.yaml", true)["config"]["widgets"][0]["settings"]["count"],
        1
    );
    fs::write(
        root.join("demo.yaml"),
        yaml.replace("default: 1\n", "default: 8\n"),
    )
    .unwrap();
    reject(
        root,
        &["check", "demo.yaml", "--set=count=3"],
        "count.default must be at most 5",
    );
}

#[test]
fn temporary_settings_and_managed_filters_do_not_change_files() {
    let temp = tempfile::tempdir().unwrap();
    let home = temp.path();
    run(home, &["new", "counts", "--template", "activity"], true);
    let package = home.join("counts");
    let manifest = package.join("widget.yaml");
    let yaml = fs::read(&manifest).unwrap();
    let output = run(
        &package,
        &[
            "check",
            "--set",
            "increment=5",
            "--set",
            "unit=rep",
            "--json",
        ],
        true,
    );
    let snapshot: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert_eq!(
        snapshot["config"]["auxiliary"][1]["settings"],
        json!({"increment":5,"unit":"rep"})
    );
    let error = run(&package, &["check", "--set", "increment=15"], false);
    assert!(String::from_utf8_lossy(&error.stderr).contains("integer from 1 to 10"));
    assert_eq!(yaml, fs::read(&manifest).unwrap());
    run(home, &["install", "counts"], true);
    let list = |filter: &str| -> Value {
        serde_json::from_slice(&run(home, &["list", filter, "--json"], true).stdout).unwrap()
    };
    assert_eq!(list("--unused")[0]["id"], "counts");
    assert_eq!(list("--modified"), json!([]));
    fs::write(
        home.join(".config/pleat/pleat.yaml"),
        "islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [counts]}}]",
    )
    .unwrap();
    fs::write(home.join(".config/pleat/widgets/counts/added"), "local").unwrap();
    assert_eq!(list("--unused"), json!([]));
    assert_eq!(list("--modified")[0]["modified"], true);
    let show = String::from_utf8(run(home, &["show", "counts", "--profile", "base"], true).stdout)
        .unwrap();
    for text in [
        "Managed package",
        "Local edits  yes",
        "added",
        "Usage across profiles",
    ] {
        assert!(show.contains(text), "{show}")
    }
    let layout = home.join(".config/pleat/pleat.yaml");
    fs::write(&layout, "islands: []\nprofiles: {work: work.yaml}").unwrap();
    fs::write(layout.with_file_name("work.yaml"), "broken: [").unwrap();
    let lookup = run(home, &["show", "counts", "--profile", "base"], true);
    assert!(String::from_utf8_lossy(&lookup.stdout).contains("Managed package"));
    assert!(String::from_utf8_lossy(&lookup.stderr).contains("Usage unknown"));
    reject(home, &["list", "--unused"], "Cannot check usage");
}

#[test]
fn package_filters_preserve_known_usage_and_distinguish_skipped_from_invalid_profiles() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let layout = root.join("pleat.yaml");
    fs::write(&layout, "islands: []").unwrap();
    for id in ["note", "spare"] {
        fs::create_dir(root.join(id)).unwrap();
        fs::write(
            root.join(id).join("widget.yaml"),
            "source: timer\nmetadata: {name: Notes, version: '1.2.3'}",
        )
        .unwrap();
        run(root, &["install", id, "--config", "pleat.yaml"], true);
    }
    fs::write(root.join("widgets/spare/extra"), "edited").unwrap();
    let list = |flags: &[&str], ok| {
        run(
            root,
            &[&["list", "--config", "pleat.yaml"], flags].concat(),
            ok,
        )
    };
    let all = list(&["--json"], true);
    let expected: Value = serde_json::from_slice(&all.stdout).unwrap();
    assert_eq!(expected.as_array().unwrap().len(), 2);
    assert_eq!(expected[0]["modified"], false);
    fs::write(
        &layout,
        "islands: []\nprofiles: {work: work.yaml, away: away.yaml}",
    )
    .unwrap();
    fs::write(root.join("work.yaml"), "widgets:\n  broken:\n    use: timer\n    settings: {unknown: 1}\n    interactions: {right: 'popup:note'}").unwrap();
    let filtered = list(&["--unused", "--modified", "--json"], true);
    assert_eq!(
        serde_json::from_slice::<Value>(&filtered.stdout).unwrap(),
        json!([expected[1]])
    );
    assert!(String::from_utf8_lossy(&filtered.stderr).contains("away"));
    let show = || {
        run(
            root,
            &[
                "show",
                "note",
                "--profile",
                "base",
                "--config",
                "pleat.yaml",
            ],
            true,
        )
    };
    let shown = String::from_utf8(show().stdout).unwrap();
    for text in [
        "Usage across profiles",
        "work",
        "broken.right opens popup",
        "work.yaml:5",
    ] {
        assert!(shown.contains(text), "{shown}");
    }
    reject(
        root,
        &["remove", "note", "--dry-run", "--config", "pleat.yaml"],
        "broken.right",
    );
    fs::write(root.join("widgets/note/extra"), "edited").unwrap();
    let all = list(&["--json"], true);
    fs::write(root.join("away.yaml"), "broken: [").unwrap();
    let partial = list(&[], true);
    let summary = String::from_utf8(partial.stdout).unwrap();
    assert!(summary.contains("2 managed packages"), "{summary}");
    assert!(
        summary
            .lines()
            .any(|l| l.contains("note") && l.contains("1.2.3") && l.contains("in use, modified")),
        "{summary}"
    );
    assert!(
        summary
            .lines()
            .any(|l| l.contains("spare") && l.contains("usage unknown, modified")),
        "{summary}"
    );
    let partial = show();
    assert!(String::from_utf8_lossy(&partial.stderr).contains("away"));
    assert!(String::from_utf8_lossy(&partial.stdout).contains("broken.right"));
    assert!(list(&["--json", "--unused"], false).stdout.is_empty());
    fs::write(&layout, "invalid: [").unwrap();
    for flags in [&["--json"][..], &["--json", "--modified"]] {
        let output = list(flags, true);
        assert_eq!(output.stdout, all.stdout);
        assert!(output.stderr.is_empty());
    }
    assert!(list(&["--json", "--unused"], false).stdout.is_empty());
}

#[test]
fn damaged_receipts_do_not_change_lookup_outcomes_or_hide_other_packages() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let layout = root.join("pleat.yaml");
    fs::write(&layout, "islands: []").unwrap();
    for id in ["note", "other"] {
        fs::create_dir(root.join(id)).unwrap();
        fs::write(
            root.join(id).join("widget.yaml"),
            "source: timer\nsettings: {n: {type: integer, default: 1, max: 5}}",
        )
        .unwrap();
        run(root, &["install", id, "--config", "pleat.yaml"], true);
    }
    let show = |profile: &str, ok| {
        let out = run(
            root,
            &[
                "show",
                "note",
                "--config",
                "pleat.yaml",
                "--profile",
                profile,
            ],
            ok,
        );
        let error = String::from_utf8(out.stderr).unwrap();
        assert!(
            error.contains("Warning:") && error.contains("invalid receipt"),
            "{error}"
        );
        (String::from_utf8(out.stdout).unwrap(), error)
    };
    fs::write(root.join("widgets/note/.pleat-install.json"), "{").unwrap();
    fs::write(&layout, "islands: [{widgets: [note]}]").unwrap();
    assert!(show("base", true).0.contains("Instance · note"));
    let unknown = show("nosuchprofile", false).1;
    assert!(
        unknown.contains("nosuchprofile") && unknown.contains("Available profiles"),
        "{unknown}"
    );
    fs::write(
        &layout,
        "islands: [{widgets: [note]}]\nwidgets: {note: {settings: {n: 6}}}",
    )
    .unwrap();
    let setting = show("base", false).1;
    assert!(
        setting.contains("note.n received 6") && setting.contains("line 2"),
        "{setting}"
    );
    fs::write(
        &layout,
        "islands: [{widgets: [note]}]\nwidgets: {note: {use: other}}",
    )
    .unwrap();
    assert!(show("base", true).0.contains("Managed package · other"));
    reject(
        root,
        &["list", "--json", "--config", "pleat.yaml"],
        "invalid receipt",
    );
    reject(
        root,
        &["remove", "note", "--config", "pleat.yaml"],
        "invalid receipt",
    );
}

#[test]
fn package_listing_never_waits_for_a_writer_on_a_nonregular_manifest() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "note"], true);
    run(root, &["install", "note"], true);
    let manifest = root.join(".config/pleat/widgets/note/widget.yaml");
    fs::rename(&manifest, manifest.with_file_name("original.yaml")).unwrap();
    assert!(
        Command::new("mkfifo")
            .arg(&manifest)
            .status()
            .unwrap()
            .success()
    );
    for args in [&[][..], &["--modified"], &["--unused"], &["--json"]] {
        let out = Command::new("timeout")
            .args(["3", env!("CARGO_BIN_EXE_pleat"), "widget", "list"])
            .args(args)
            .env_clear()
            .env("HOME", root)
            .current_dir(root)
            .output()
            .unwrap();
        assert!(out.status.success(), "{args:?}: {out:?}");
        if args.contains(&"--json") {
            assert_eq!(
                serde_json::from_slice::<Value>(&out.stdout).unwrap()[0]["modified"],
                true
            );
        } else {
            let text = String::from_utf8(out.stdout).unwrap();
            assert!(text.contains("note") && text.contains("modified"), "{text}");
        }
    }
}

#[test]
fn unused_warns_about_an_explicitly_missing_layout_without_polluting_json() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    run(root, &["new", "note"], true);
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    let out = run(
        root,
        &["list", "--config", "missing.yaml", "--unused", "--json"],
        true,
    );
    assert_eq!(
        serde_json::from_slice::<Value>(&out.stdout).unwrap()[0]["id"],
        "note"
    );
    let error = String::from_utf8(out.stderr).unwrap();
    assert!(
        error.contains("~/missing.yaml") && error.contains("empty layout"),
        "{error}"
    );
    assert!(
        run(root, &["list", "--config", "missing.yaml", "--json"], true)
            .stderr
            .is_empty()
    );
}

#[test]
fn package_inspection_keeps_managed_identity_separate_from_the_selected_instance() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    fs::create_dir(root.join("note")).unwrap();
    fs::write(
        root.join("note/widget.yaml"),
        "source: timer\ninteractions: {right: 'popup:note'}",
    )
    .unwrap();
    run(root, &["install", "note"], true);
    let show = |id: &str, ok| {
        String::from_utf8(run(root, &["show", id, "--profile", "base"], ok).stdout).unwrap()
    };
    assert!(show("note", true).contains("Managed package · note"));
    let unused = || {
        serde_json::from_slice::<Value>(&run(root, &["list", "--unused", "--json"], true).stdout)
            .unwrap()
    };
    assert_eq!(unused()[0]["id"], "note");
    run(root, &["remove", "note", "--dry-run"], true);
    let config = root.join(".config/pleat");
    let layout = config.join("pleat.yaml");
    let dir = config.join("widgets/note");
    fs::write(
        &layout,
        "islands: [{widgets: [journal]}]\nwidgets: {journal: {use: note}}",
    )
    .unwrap();
    assert_eq!(unused(), json!([]));
    let output = show("journal", true);
    assert!(
        output.contains("Instance · journal") && output.contains("Managed package · note"),
        "{output}"
    );
    fs::write(config.join("widgets/manual.yaml"), "source: timer").unwrap();
    for id in ["manual", "timer"] {
        assert!(!show(id, true).contains("Managed package"));
    }
    fs::write(dir.join("widget.yaml"), "broken: [").unwrap();
    fs::write(dir.join("local\nfile"), "edit").unwrap();
    let shown = show("note", false);
    assert!(
        shown.contains("Local edits  yes") && shown.contains("local\\nfile"),
        "{shown}"
    );
    fs::write(&layout, "islands: []").unwrap();
    fs::remove_file(dir.join("widget.yaml")).unwrap();
    assert!(show("note", false).contains("Managed package · note"));
}

#[test]
fn package_plans_protect_shortcuts_on_activities_and_incomplete_widgets() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let original = "icon: N\npopup: {}";
    fs::create_dir(root.join("note")).unwrap();
    fs::write(root.join("note/widget.yaml"), original).unwrap();
    fs::write(
        root.join("pleat.yaml"),
        "islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [counter]}}]",
    )
    .unwrap();
    fs::create_dir(root.join("widgets")).unwrap();
    let counter = root.join("widgets/counter.yaml");
    fs::write(
        &counter,
        "source: timer\ninteractions: {left: 'popup:note'}",
    )
    .unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    fs::write(root.join("note/widget.yaml"), "icon: N\naction: [echo]").unwrap();
    for action in ["update", "remove"] {
        let args = [action, "note", "--config", "pleat.yaml", "--dry-run"];
        let reason = if action == "update" {
            "note has no popup"
        } else {
            "counter.left"
        };
        reject(root, &args, reason);
        reject(root, &args[..4], reason);
    }
    assert_eq!(
        fs::read_to_string(root.join("widgets/note/widget.yaml")).unwrap(),
        original
    );
    fs::write(root.join("pleat.yaml"), "islands: []").unwrap();
    fs::write(
        &counter,
        "icon: C\ninteractions: {left: 'popup:note'}\npopup: {qml: Missing.qml}",
    )
    .unwrap();
    let unused = run(
        root,
        &["list", "--config", "pleat.yaml", "--unused", "--json"],
        true,
    );
    assert_eq!(
        serde_json::from_slice::<Value>(&unused.stdout).unwrap(),
        json!([])
    );
    reject(
        root,
        &["remove", "note", "--config", "pleat.yaml", "--dry-run"],
        "counter.left",
    );
    fs::write(&counter, "icon: C\npopup: {qml: Missing.qml}").unwrap();
    fs::write(
        root.join("pleat.yaml"),
        "islands: [{widgets: [clock]}]\nbar: {clock: {interactions: {left: 'popup:note'}}}",
    )
    .unwrap();
    run(
        root,
        &["remove", "note", "--config", "pleat.yaml", "--dry-run"],
        true,
    );
}

#[test]
fn package_shortcuts_use_the_runtime_clock_in_every_role() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir(root.join("shortcut")).unwrap();
    let source = root.join("shortcut/widget.yaml");
    let definition = "source: timer\ninteractions: {left: 'popup:bar.clock'}";
    fs::write(&source, definition).unwrap();
    let layout = root.join("pleat.yaml");
    let install = ["install", "shortcut", "--config", "pleat.yaml", "--dry-run"];
    for islands in [
        "[]",
        "[{widgets: [shortcut]}]",
        "[{position: center, widgets: [bar.clock], dynamic: {activities: [shortcut]}}]",
    ] {
        fs::write(&layout, format!("islands: {islands}")).unwrap();
        run(root, &install, true);
    }
    for setup in [
        "islands: []\nbar: {clock: {visible: false}}",
        "islands: [{widgets: [clock]}]",
    ] {
        fs::write(&layout, setup).unwrap();
        reject(root, &install, "popup target 'bar.clock'");
    }
    fs::write(&layout, "islands: [{widgets: [bar.workspaces]}]").unwrap();
    fs::write(&source, definition.replace("bar.clock", "bar.workspaces")).unwrap();
    reject(root, &install, "popup target 'bar.workspaces'");
}

#[test]
fn package_inspection_keeps_saved_shortcuts_out_of_runtime_watches() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let layout = root.join("pleat.yaml");
    fs::write(
        &layout,
        "islands: []\nwidgets: {spare: {use: timer, interactions: {right: 'popup:note'}}}",
    )
    .unwrap();
    fs::create_dir(root.join("widgets")).unwrap();
    let note = root.join("widgets/note.yaml");
    fs::write(&note, "icon: N\npopup: {}").unwrap();
    let defaults = Path::new(env!("CARGO_MANIFEST_DIR")).join("config");
    let usage = pleat::usage(&layout, &defaults).unwrap();
    assert!(usage.references.iter().any(|(_, r)| r.definition == "note"));
    let snapshot = pleat::snapshot(&layout, &defaults, None);
    assert!(!snapshot.inspection.requires_provider("note"));
    let json = serde_json::to_value(&snapshot).unwrap();
    assert!(json.get("config").is_some(), "{json}");
    assert!(!json["watch"].as_array().unwrap().contains(&json!(note)));
}

#[test]
fn changes_ignore_unrelated_provider_failures_but_require_readable_profiles() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let layout = root.join("pleat.yaml");
    fs::create_dir(root.join("widgets")).unwrap();
    fs::write(root.join("widgets/broken.yaml"), "icon: [").unwrap();
    fs::write(&layout, "islands: [{widgets: [broken, missing, other]}]\nwidgets: {other: {use: timer, settings: {wrong: true}}}").unwrap();
    run(root, &["new", "note", "--template", "popup"], true);
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    let update = ["update", "note", "--config", "pleat.yaml", "--dry-run"];
    let remove = ["remove", "note", "--config", "pleat.yaml", "--dry-run"];
    fs::write(root.join("note/extra"), "new file").unwrap();
    run(root, &update, true);
    run(root, &update[..4], true);
    assert!(root.join("widgets/note/extra").is_file());
    fs::write(&layout, "islands: []\nprofiles: {work: work.yaml}").unwrap();
    fs::write(root.join("work.yaml"), "widgets: [").unwrap();
    for command in [&update[..], &update[..4]] {
        let output = run(root, command, true);
        assert!(String::from_utf8_lossy(&output.stdout).contains("up to date"));
    }
    reject(
        root,
        &remove,
        "cannot establish package dependencies for profile work",
    );
    fs::write(
        &layout,
        "islands: [{widgets: [note]}]\nprofiles: {away: absent.yaml, work: work.yaml}",
    )
    .unwrap();
    let blocked = String::from_utf8(run(root, &remove, false).stderr).unwrap();
    for text in [
        "cannot establish package dependencies for profile work",
        "profile base",
        "Skipped unavailable profile 'away'",
        "pleat.yaml:1",
    ] {
        assert!(blocked.contains(text), "{blocked}");
    }
    fs::write(&layout, "islands: [{widgets: [broken]}]").unwrap();
    run(root, &remove, true);
    run(root, &remove[..4], true);
    assert!(!root.join("widgets/note").exists());
}

#[test]
fn setting_failures_identify_the_definition_and_the_winning_value() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir(root.join("note")).unwrap();
    let source = root.join("note/widget.yaml");
    let original = "source: timer\nsettings: {n: {type: integer, default: 1, min: 1, max: 10}}";
    fs::write(&source, original).unwrap();
    fs::write(root.join("pleat.yaml"), "islands: [{widgets: [reader]}]\nprofiles: {work: work.yaml}\nwidgets: {reader: {use: note, settings: {n: 2}}}").unwrap();
    fs::write(
        root.join("work.yaml"),
        "widgets:\n  reader: {settings: {n: 7}}",
    )
    .unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    let update = ["update", "note", "--config", "pleat.yaml", "--dry-run"];
    for (candidate, expected) in [
        (original.replace("max: 10", "max: 6"), "integer from 1 to 6"),
        ("source: timer".to_owned(), "setting not declared"),
    ] {
        fs::write(&source, candidate).unwrap();
        for args in [&update[..], &update[..4]] {
            let err = String::from_utf8(run(root, args, false).stderr).unwrap();
            assert_eq!(err.matches("reader.n received 7").count(), 1, "{err}");
            for text in [
                "work.yaml: line 2",
                "integer from 1 to 10",
                expected,
                "installed copy is unchanged",
            ] {
                assert!(err.contains(text), "{err}");
            }
        }
    }
    fs::write(
        root.join("widgets/other.yaml"),
        original.replace("max: 10", "max: 3"),
    )
    .unwrap();
    fs::write(
        root.join("work.yaml"),
        "widgets: {other: {settings: {n: 7}}}",
    )
    .unwrap();
    fs::write(
        &source,
        format!("{original}\ninteractions: {{left: 'popup:other'}}"),
    )
    .unwrap();
    let err = String::from_utf8(run(root, &update, false).stderr).unwrap();
    assert!(
        err.contains("other.n received 7") && err.contains("integer from 1 to 3"),
        "{err}"
    );
    assert!(
        !err.contains("integer from 1 to 10") && !err.contains(".tmp"),
        "{err}"
    );
    assert_eq!(
        fs::read_to_string(root.join("widgets/note/widget.yaml")).unwrap(),
        original
    );
}

#[test]
fn changing_a_button_cannot_strand_an_implicit_clock_shortcut() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir(root.join("desk")).unwrap();
    let manifest = root.join("desk/widget.yaml");
    fs::write(&manifest, "source: timer").unwrap();
    fs::write(root.join("pleat.yaml"), "islands: [{widgets: [desk, timer]}]\nwidgets: {timer: {interactions: {right: 'popup:bar.clock'}}}").unwrap();
    run(root, &["install", "desk", "--config", "pleat.yaml"], true);
    fs::write(&manifest, "source: clock").unwrap();
    reject(
        root,
        &["update", "desk", "--config", "pleat.yaml"],
        "popup target 'bar.clock'",
    );
    for setup in [
        "islands: [{widgets: [desk, timer, clock]}]",
        "islands: [{widgets: [desk, timer]}]\nbar: {clock: {visible: false}}",
    ] {
        fs::write(
            root.join("pleat.yaml"),
            format!("{setup}\nwidgets: {{timer: {{interactions: {{right: 'popup:bar.clock'}}}}}}"),
        )
        .unwrap();
        run(
            root,
            &["update", "desk", "--config", "pleat.yaml", "--dry-run"],
            true,
        );
    }
}

#[test]
fn package_errors_show_original_asset_paths_with_the_installed_id() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir(root.join("my source")).unwrap();
    let manifest = root.join("my source/widget.yaml");
    let args = ["install", "my source", "--as", "book", "--dry-run"];
    for (definition, path) in [
        ("icon: N\naction: [./open]", "~/my source/open"),
        ("icon: N\npopup: {qml: Note.qml}", "~/my source/Note.qml"),
    ] {
        fs::write(&manifest, definition).unwrap();
        for command in [&args[..], &args[..4]] {
            let err = String::from_utf8(run(root, command, false).stderr).unwrap();
            for expected in ["~/my source/widget.yaml: line 2", "book.", path] {
                assert!(err.contains(expected), "{err}");
            }
            assert!(!err.contains(".tmp"), "{err}");
        }
    }
    assert!(!root.join(".config/pleat/widgets/book").exists());
}

#[test]
fn saved_shortcuts_follow_cycles_with_the_aliases_of_each_profile() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let layout = root.join("pleat.yaml");
    fs::write(&layout, "islands: []").unwrap();
    for (id, manifest) in [
        ("note", "source: timer"),
        (
            "bridge",
            "source: timer\ninteractions: {left: 'popup:note', right: 'popup:dormant'}",
        ),
    ] {
        fs::create_dir(root.join(id)).unwrap();
        fs::write(root.join(id).join("widget.yaml"), manifest).unwrap();
        run(root, &["install", id, "--config", "pleat.yaml"], true);
    }
    fs::write(&layout, "islands: []\nprofiles: {work: work.yaml}\nwidgets:\n  dormant: {use: timer, interactions: {left: 'popup:bridge'}}").unwrap();
    fs::write(root.join("work.yaml"), "islands: [{position: center, widgets: [bar.clock], dynamic: {activities: [bridge]}}]\nwidgets: {note: {use: timer}}").unwrap();
    fs::write(root.join("note/widget.yaml"), "icon: N\naction: [echo]").unwrap();
    let target = root.join("widgets/note");
    let receipt = fs::read(target.join(".pleat-install.json")).unwrap();
    for (op, reason) in [("remove", "bridge.left"), ("update", "note has no popup")] {
        let args = [op, "note", "--config", "pleat.yaml", "--dry-run"];
        for command in [&args[..], &args[..4]] {
            let error = String::from_utf8(run(root, command, false).stderr).unwrap();
            assert!(
                error.contains("profile base")
                    && error.contains(reason)
                    && error.contains("bridge/widget.yaml"),
                "{error}"
            );
            assert!(!error.contains("profile work"), "{error}");
            assert_eq!(
                fs::read(target.join(".pleat-install.json")).unwrap(),
                receipt
            );
            assert_eq!(
                fs::read_to_string(target.join("widget.yaml")).unwrap(),
                "source: timer"
            );
        }
    }
    fs::write(&layout, "islands: []\nprofiles: {work: work.yaml}").unwrap();
    run(
        root,
        &["remove", "note", "--config", "pleat.yaml", "--dry-run"],
        true,
    );
}

#[test]
fn a_placement_and_an_independent_override_both_block_removal() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    run(root, &["new", "note"], true);
    fs::write(
        root.join("pleat.yaml"),
        "islands:\n  - widgets: [note]\nwidgets:\n  note: {label: Clock}",
    )
    .unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    let blocked =
        String::from_utf8(run(root, &["remove", "note", "--config", "pleat.yaml"], false).stderr)
            .unwrap();
    for text in ["pleat.yaml:2", "pleat.yaml:4", "saved overrides"] {
        assert!(blocked.contains(text), "{blocked}");
    }
}

#[test]
fn layout_assets_see_the_proposed_package_before_install_and_replacement() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let source = root.join("note");
    fs::create_dir(&source).unwrap();
    fs::write(source.join("widget.yaml"), "icon: N\npopup: {}").unwrap();
    fs::write(source.join("Panel.qml"), "import QtQuick\nItem {}").unwrap();
    fs::write(root.join("pleat.yaml"), "islands: [{widgets: [note]}]\nwidgets:\n  note:\n    popup:\n      qml: widgets/note/Panel.qml").unwrap();
    let install = ["install", "note", "--config", "pleat.yaml", "--dry-run"];
    run(root, &install, true);
    assert!(!root.join("widgets").exists());
    run(root, &install[..4], true);
    let target = root.join("widgets/note");
    let receipt = fs::read(target.join(".pleat-install.json")).unwrap();
    fs::remove_file(source.join("Panel.qml")).unwrap();
    let update = ["update", "note", "--config", "pleat.yaml", "--dry-run"];
    for command in [&update[..], &update[..4]] {
        let error = String::from_utf8(run(root, command, false).stderr).unwrap();
        for text in ["pleat.yaml: line 5", "widgets.note.popup.qml", "Panel.qml"] {
            assert!(error.contains(text), "{error}");
        }
        assert!(!error.contains(".tmp"), "{error}");
        assert_eq!(
            fs::read(target.join(".pleat-install.json")).unwrap(),
            receipt
        );
        assert!(target.join("Panel.qml").is_file());
    }
}

#[test]
fn other_widgets_can_depend_on_package_files_without_using_its_definition() {
    use std::os::unix::fs::PermissionsExt;
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let source = root.join("note");
    fs::create_dir(&source).unwrap();
    fs::write(source.join("widget.yaml"), "source: timer").unwrap();
    fs::write(source.join("Panel.qml"), "import QtQuick\nItem {}").unwrap();
    fs::write(source.join("open"), "#!/bin/sh\nexit 1").unwrap();
    fs::set_permissions(source.join("open"), fs::Permissions::from_mode(0o755)).unwrap();
    fs::write(root.join("pleat.yaml"), "islands: []").unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    let target = root.join("widgets/note");
    let receipt = fs::read(target.join(".pleat-install.json")).unwrap();
    fs::create_dir(root.join("widgets/reader")).unwrap();
    fs::write(
        root.join("widgets/reader/widget.yaml"),
        "icon: R\npopup: {}",
    )
    .unwrap();
    symlink("widgets/note", root.join("shared")).unwrap();
    for panel in ["widgets/note/Panel.qml", "shared/Panel.qml"] {
        fs::write(
            root.join("pleat.yaml"),
            format!(
                "islands: [{{widgets: [reader]}}]\nwidgets: {{reader: {{popup: {{qml: {panel}}}}}}}"
            ),
        )
        .unwrap();
        fs::remove_file(source.join("Panel.qml")).unwrap();
        for action in ["update", "remove"] {
            let command = [action, "note", "--config", "pleat.yaml", "--dry-run"];
            reject(root, &command, "Panel.qml");
            reject(root, &command[..4], "Panel.qml");
        }
        fs::write(source.join("Panel.qml"), "import QtQuick\nItem {}").unwrap();
    }
    fs::write(root.join("pleat.yaml"), "islands: [{widgets: [reader]}]").unwrap();
    fs::write(
        root.join("widgets/reader/widget.yaml"),
        "icon: R\naction: [./../note/open]",
    )
    .unwrap();
    fs::set_permissions(source.join("open"), fs::Permissions::from_mode(0o644)).unwrap();
    reject(
        root,
        &["update", "note", "--config", "pleat.yaml"],
        "expected an executable",
    );
    reject(
        root,
        &["remove", "note", "--config", "pleat.yaml"],
        "note/open",
    );
    // A rejected setting cannot hide either external file. The helper is
    // inherited from the manifest and the popup comes from the layout.
    fs::write(root.join("pleat.yaml"), "islands: []\nwidgets:\n  reader:\n    settings: {unknown: 1}\n    popup: {qml: widgets/note/Panel.qml}").unwrap();
    fs::remove_file(source.join("Panel.qml")).unwrap();
    for action in ["update", "remove"] {
        let args = [action, "note", "--config", "pleat.yaml", "--dry-run"];
        for command in [&args[..], &args[..4]] {
            let err = String::from_utf8(run(root, command, false).stderr).unwrap();
            for path in ["note/open", "note/Panel.qml"] {
                assert!(err.contains(path), "{err}");
            }
            assert!(!err.contains("unknown widget setting"), "{err}");
        }
    }
    fs::write(source.join("Panel.qml"), "import QtQuick\nItem {}").unwrap();
    fs::set_permissions(source.join("open"), fs::Permissions::from_mode(0o755)).unwrap();
    fs::write(source.join("extra"), "unrelated").unwrap();
    run(
        root,
        &["update", "note", "--config", "pleat.yaml", "--dry-run"],
        true,
    );
    assert_eq!(
        fs::read(target.join(".pleat-install.json")).unwrap(),
        receipt
    );
}

#[test]
fn relative_paths_are_resolved_from_the_published_manifest() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    fs::create_dir_all(root.join("setup/widgets")).unwrap();
    fs::write(root.join("setup/pleat.yaml"), "islands: []").unwrap();
    fs::create_dir(root.join("note")).unwrap();
    fs::write(
        root.join("note/widget.yaml"),
        "icon: N\npopup: {qml: ../../../Panel.qml}",
    )
    .unwrap();
    fs::write(
        root.join("setup/widgets/Panel.qml"),
        "import QtQuick\nItem {}",
    )
    .unwrap();
    let args = [
        "install",
        "note",
        "--config",
        "setup/pleat.yaml",
        "--dry-run",
    ];
    reject(root, &args, "missing popup");
    reject(root, &args[..4], "missing popup");
    fs::write(root.join("Panel.qml"), "import QtQuick\nItem {}").unwrap();
    run(root, &args, true);
    run(root, &args[..4], true);
}

#[test]
fn previews_inherit_the_same_directory_permissions_as_publication() {
    use std::os::unix::fs::PermissionsExt;
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let widgets = root.join("widgets");
    fs::create_dir(&widgets).unwrap();
    fs::set_permissions(&widgets, fs::Permissions::from_mode(0o2755)).unwrap();
    fs::create_dir_all(root.join("note/sub")).unwrap();
    fs::write(root.join("note/widget.yaml"), "source: timer").unwrap();
    fs::write(root.join("pleat.yaml"), "islands: []").unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    let installed = widgets.join("note");
    let receipt = fs::read(installed.join(".pleat-install.json")).unwrap();
    assert_ne!(
        installed
            .join("sub")
            .metadata()
            .unwrap()
            .permissions()
            .mode()
            & 0o2000,
        0
    );
    fs::write(root.join("pleat.yaml"), "islands: [").unwrap();
    let args = ["update", "note", "--config", "pleat.yaml", "--dry-run"];
    for command in [&args[..], &args[..4]] {
        let output = String::from_utf8(run(root, command, true).stdout).unwrap();
        assert!(
            output.contains("up to date") && !output.contains("Changed"),
            "{output}"
        );
        assert_eq!(
            fs::read(installed.join(".pleat-install.json")).unwrap(),
            receipt
        );
        assert_eq!(fs::read_dir(&widgets).unwrap().count(), 1);
    }
}

#[test]
fn popup_only_packages_use_the_profiles_that_reach_them() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    fs::write(
        root.join("pleat.yaml"),
        "islands: []\nprofiles: {work: work.yaml}",
    )
    .unwrap();
    let work = root.join("work.yaml");
    let layout = "islands: [{widgets: [timer]}]\nwidgets:\n  timer: {interactions: {left: 'popup:note'}}\n  journal: {use: calendar}";
    fs::write(&work, layout).unwrap();
    fs::create_dir(root.join("note")).unwrap();
    let manifest = root.join("note/widget.yaml");
    let original = "source: timer\ninteractions: {right: 'popup:journal'}";
    fs::write(&manifest, original).unwrap();
    let install = ["install", "note", "--config", "pleat.yaml", "--dry-run"];
    for cmd in [&install[..], &install[..4]] {
        let out = run(root, cmd, true);
        assert!(
            !String::from_utf8(out.stderr)
                .unwrap()
                .contains("Still missing")
        );
    }
    let update = ["update", "note", "--config", "pleat.yaml", "--dry-run"];
    for (i, placement) in ["[{widgets: [timer]}]", "[]"].into_iter().enumerate() {
        // Also exercise an unplaced sender and a transitive, cyclic shortcut.
        let mut selected = layout.replace("[{widgets: [timer]}]", placement);
        if i == 1 {
            selected = selected.replace("popup:note", "popup:bridge");
            selected.push_str("\n  bridge: {use: timer, interactions: {right: 'popup:note', middle: 'popup:timer'}}");
        }
        fs::write(&work, selected).unwrap();
        fs::write(&manifest, format!("{original}\nicon: B{i}")).unwrap();
        run(root, &update, true);
        run(root, &update[..4], true);
    }
    fs::write(&work, "islands: []").unwrap();
    fs::write(&manifest, original).unwrap();
    reject(root, &update, "journal");
}

fn layout_valid(root: &Path) {
    let out = Command::new(env!("CARGO_BIN_EXE_pleat"))
        .current_dir(root)
        .env_clear()
        .env("HOME", root)
        .args(["check", "--config", "pleat.yaml", "--json"])
        .output()
        .unwrap();
    assert!(out.status.success(), "{out:?}");
}

fn remains_installed(root: &Path, operation: &str, message: &str) {
    let installed = root.join("widgets/note");
    let manifest = installed.join("widget.yaml");
    let receipt = installed.join(".pleat-install.json");
    let original = fs::read(&manifest).unwrap();
    let previous = fs::read(&receipt).unwrap();
    layout_valid(root);
    let args = [operation, "note", "--config", "pleat.yaml", "--dry-run"];
    for cmd in [&args[..], &args[..4]] {
        reject(root, cmd, message);
        assert_eq!(fs::read(&manifest).unwrap(), original);
        assert_eq!(fs::read(&receipt).unwrap(), previous);
        layout_valid(root);
    }
}

#[test]
fn proposed_assets_obey_kernel_traversal_requirements() {
    use std::os::unix::fs::PermissionsExt;
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    let source = root.join("note");
    fs::create_dir(&source).unwrap();
    let manifest = source.join("widget.yaml");
    fs::write(&manifest, "icon: N\npopup: {}").unwrap();
    fs::write(root.join("pleat.yaml"), "islands: [{widgets: [note]}]").unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    fs::write(root.join("Panel.qml"), "Item {}").unwrap();
    fs::write(source.join("Panel.qml"), "Item {}").unwrap();
    for (i, path) in [
        "Panel.qml/",
        "Panel.qml/.",
        "widgets/note/Panel.qml/",
        "widgets/note/Panel.qml/.",
    ]
    .iter()
    .enumerate()
    {
        let link = root.join(format!("via-{i}.qml"));
        symlink(path, &link).unwrap();
        fs::write(
            &manifest,
            format!("icon: N\npopup: {{qml: {}}}", link.display()),
        )
        .unwrap();
        remains_installed(root, "update", "note.popup.qml");
    }
    fs::create_dir(source.join("assets")).unwrap();
    let overlong = format!("{}Panel.qml", "assets/../".repeat(425));
    fs::write(&manifest, format!("icon: N\npopup: {{qml: {overlong}}}")).unwrap();
    remains_installed(root, "update", "note.popup.qml");
    let closed = root.join("closed");
    fs::create_dir(&closed).unwrap();
    fs::set_permissions(&closed, fs::Permissions::from_mode(0o400)).unwrap();
    for path in ["Panel.qml", "widgets/note/Panel.qml"] {
        let asset = closed.join("..").join(path);
        if !asset.is_file() {
            fs::write(
                &manifest,
                format!("icon: N\npopup: {{qml: {}}}", asset.display()),
            )
            .unwrap();
            remains_installed(root, "update", "note.popup.qml");
        }
    }
}

#[test]
fn package_directories_used_in_transit_are_dependencies() {
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    fs::create_dir_all(root.join("note/assets")).unwrap();
    fs::write(root.join("note/widget.yaml"), "source: timer").unwrap();
    fs::write(root.join("note/Panel.qml"), "Item {}").unwrap();
    let layout = root.join("pleat.yaml");
    fs::write(&layout, "islands: []").unwrap();
    run(root, &["install", "note", "--config", "pleat.yaml"], true);
    fs::write(&layout, "islands: [{widgets: [reader]}]").unwrap();
    let reader = root.join("widgets/reader.yaml");
    fs::write(root.join("widgets/Panel.qml"), "Item {}").unwrap();
    fs::remove_dir(root.join("note/assets")).unwrap();
    symlink("note/assets", root.join("widgets/assets-link")).unwrap();
    symlink(
        "note/assets/../Panel.qml",
        root.join("widgets/indirect.qml"),
    )
    .unwrap();
    let defaults = Path::new(env!("CARGO_MANIFEST_DIR")).join("config");
    for path in [
        "note/assets/../Panel.qml",
        "assets-link/../Panel.qml",
        "indirect.qml",
        "note/assets/../../Panel.qml",
        "note/../Panel.qml",
    ] {
        fs::write(&reader, format!("icon: R\npopup: {{qml: {path}}}")).unwrap();
        let usage = pleat::usage(&layout, &defaults).unwrap();
        assert!(
            usage.references.iter().any(|(_, r)| r.definition == "note"
                && r.instance == "reader"
                && r.site.file == reader),
            "{path}"
        );
        let unused = run(
            root,
            &["list", "--unused", "--json", "--config", "pleat.yaml"],
            true,
        );
        assert_eq!(
            serde_json::from_slice::<Value>(&unused.stdout).unwrap(),
            json!([]),
            "{path}"
        );
        remains_installed(root, "remove", "reader.yaml");
        if path != "note/../Panel.qml" {
            remains_installed(root, "update", "reader.popup.qml");
        } else {
            // This lookup still traverses note, but the broken endpoint
            // is outside the package and does not change with this update.
            fs::write(
                root.join("widgets/other.yaml"),
                "icon: T\npopup: {qml: note/../missing.qml}",
            )
            .unwrap();
            run(root, &["update", "note", "--config", "pleat.yaml"], true);
            layout_valid(root);
        }
    }
}

#[test]
fn first_preview_models_the_directories_install_will_create() {
    use std::os::unix::fs::PermissionsExt;
    let temp = tempfile::tempdir().unwrap();
    let root = temp.path();
    fs::create_dir(root.join("note")).unwrap();
    fs::write(
        root.join("note/widget.yaml"),
        "icon: N\npopup: {qml: ../../Panel.qml}",
    )
    .unwrap();
    fs::write(root.join("Panel.qml"), "Item {}").unwrap();
    fs::write(root.join("pleat.yaml"), "islands: [{widgets: [note]}]").unwrap();
    let install = ["install", "note", "--config", "pleat.yaml", "--dry-run"];
    fs::set_permissions(root, fs::Permissions::from_mode(0o555)).unwrap();
    if tempfile::tempdir_in(root).is_err() {
        for cmd in [&install[..], &install[..4]] {
            reject(root, cmd, "Permission denied");
        }
    }
    fs::set_permissions(root, fs::Permissions::from_mode(0o700)).unwrap();
    run(root, &install, true);
    assert!(!root.join("widgets").exists());
    run(root, &install[..4], true);
    layout_valid(root);
}

#[test]
fn package_changes_cannot_invalidate_configuration_inputs() {
    for kind in [
        "import",
        "profile",
        "entry",
        "definition",
        "directory",
        "theme",
    ] {
        let temp = tempfile::tempdir().unwrap();
        let root = temp.path();
        let layout = root.join("pleat.yaml");
        fs::write(&layout, "islands: []").unwrap();
        fs::create_dir_all(root.join("note/shared")).unwrap();
        fs::write(root.join("note/widget.yaml"), "source: timer").unwrap();
        let fragment = root.join("note/shared/widget.yaml");
        let original = if kind == "theme" {
            "foreground = \"#123456\""
        } else if matches!(kind, "definition" | "directory") {
            "source: timer"
        } else {
            "islands: [{widgets: [timer]}]"
        };
        fs::write(&fragment, original).unwrap();
        run(root, &["install", "note", "--config", "pleat.yaml"], true);
        let input = "widgets/note/shared/widget.yaml";
        match kind {
            "theme" => {
                let theme = root.join(".local/state/omarchy/current/theme");
                fs::create_dir_all(&theme).unwrap();
                symlink(root.join(input), theme.join("colors.toml")).unwrap();
            }
            "entry" => {
                fs::remove_file(&layout).unwrap();
                symlink(input, &layout).unwrap();
            }
            "import" => {
                fs::write(root.join("nested.yaml"), format!("imports: [{input}]")).unwrap();
                fs::write(&layout, "imports: [nested.yaml]").unwrap();
            }
            "profile" => {
                fs::write(&layout, format!("profiles: {{work: {input}}}\nislands: []")).unwrap()
            }
            _ => {
                if kind == "directory" {
                    symlink("note/shared", root.join("widgets/reader")).unwrap();
                } else {
                    symlink("note/shared/widget.yaml", root.join("widgets/reader.yaml")).unwrap();
                }
                fs::write(&layout, "islands: [{widgets: [reader]}]").unwrap();
            }
        }
        let implicated = match kind {
            "theme" => "colors.toml",
            "entry" => "pleat.yaml",
            "definition" | "directory" => "reader",
            _ => "shared/widget.yaml",
        };
        remains_installed(root, "remove", implicated);
        fs::write(&fragment, "invalid: [").unwrap();
        remains_installed(root, "update", implicated);
        fs::remove_file(&fragment).unwrap();
        remains_installed(root, "update", implicated);
        // Updating other files while preserving this input is safe.
        fs::write(&fragment, original).unwrap();
        fs::write(root.join("note/extra"), "ok").unwrap();
        run(root, &["update", "note", "--config", "pleat.yaml"], true);
        layout_valid(root);
        let defaults = Path::new(env!("CARGO_MANIFEST_DIR")).join("config");
        assert!(
            pleat::usage(&layout, &defaults)
                .unwrap()
                .unchecked
                .is_empty()
        );
    }
}

#[test]
fn standalone_checks_show_external_files_and_resolved_commands_without_running_them() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    fs::create_dir(root.join("sub")).unwrap();
    fs::write(root.join("External.qml"), "this is invalid QML").unwrap();
    fs::write(root.join("sub/demo.yaml"), format!(
        "icon: N\npopup: {{qml: {}/External.qml}}\nsettings:\n  n: {{type: integer, default: 4, max: 9, description: Pages}}\naction: [/usr/bin/touch, marker, '{{settings.n}}']", root.display()
    )).unwrap();
    let output = run(root, &["check", "sub/demo.yaml"], true);
    let text = String::from_utf8(output.stdout).unwrap();
    for field in [
        "~/External.qml",
        "demo.yaml",
        "Pages",
        "at most 9",
        "default 4",
        r#"["/usr/bin/touch","marker","4"]"#,
    ] {
        assert!(text.contains(field), "{field}: {text}");
    }
    assert!(!root.join("marker").exists());
    let data = check(root, "sub/demo.yaml", true);
    assert_eq!(data.as_object().unwrap().len(), 3);
    fs::write(
        root.join("stats.yaml"),
        "source: resources\nmonitor: [/usr/bin/touch, marker]",
    )
    .unwrap();
    let output = run(root, &["check", "stats.yaml"], true);
    assert!(
        String::from_utf8(output.stdout)
            .unwrap()
            .contains(r#"["/usr/bin/touch","marker"]"#)
    );
    assert!(!root.join("marker").exists());
}

#[test]
fn popup_guidance_matches_the_standalone_input() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let body = "source: timer\ninteractions: {left: 'popup:calendar'}";
    fs::write(root.join("single.yaml"), body).unwrap();
    let flat = run(root, &["check", "single.yaml"], false);
    let message = String::from_utf8(flat.stderr).unwrap();
    assert!(
        message.contains("pleat check --config") && !message.contains("widget install"),
        "{message}"
    );
    fs::create_dir_all(root.join("my widgets/note")).unwrap();
    fs::write(root.join("my widgets/note/widget.yaml"), body).unwrap();
    for path in ["my widgets/note", "my widgets/note/widget.yaml"] {
        reject(
            root,
            &["check", path],
            "pleat widget install ~/'my widgets/note' --dry-run --config",
        );
    }
    fs::write(root.join("pleat.yaml"), "islands: []").unwrap();
    run(
        root,
        &[
            "install",
            "my widgets/note",
            "--as",
            "reading",
            "--config",
            "pleat.yaml",
        ],
        true,
    );
    reject(
        root,
        &["check", "widgets/reading"],
        "pleat widget update reading --dry-run",
    );
}

#[test]
fn only_private_widget_reports_include_preview_components_and_rejected_source() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let path = root.join("note.yaml");
    let report = |ok| {
        let output = run(
            root,
            &["check", "note.yaml", "--json", "--runtime-report"],
            ok,
        );
        serde_json::from_slice::<Value>(&output.stdout).unwrap()
    };
    for (body, line) in [
        ("icon: R\nlabel: [", 2),
        ("icon: R\nicon: S", 2),
        ("icon: R\ntrue: S", 2),
        ("icon: R\nactivity: {qml: Missing.qml}", 2),
        ("icon: R\nactivity: {unknown: true}", 2),
        ("icon: R\nactivity: {qml: 1}", 2),
        ("icon: R\npopup: {qml: Missing.qml}", 2),
        ("icon: R\nunknown: 1", 2),
        (
            "icon: R\nsettings:\n  step: {type: integer, default: 7, max: 5}",
            3,
        ),
    ] {
        fs::write(&path, body).unwrap();
        let public = check(root, "note.yaml", false);
        assert_eq!(public.as_object().unwrap().len(), 3);
        let private = report(false);
        assert_eq!(public["error"], private["error"]);
        assert_eq!(
            private["excerpt"],
            json!({
                "file": path, "line": line, "text": body.lines().nth(line - 1).unwrap()
            }),
            "{private}"
        );
    }
    fs::write(root.join("Tally.qml"), "not valid QML").unwrap();
    fs::write(&path, "icon: R\nactivity: {qml: Tally.qml}").unwrap();
    let public = check(root, "note.yaml", true);
    let private = report(true);
    assert_eq!(public.as_object().unwrap().len(), 3);
    assert_eq!(public["config"], private["config"]);
    assert_eq!(
        private["activity"],
        public["config"]["auxiliary"][1]["activity"]["qml"]
    );
    assert!(private["activity"].is_string());
}

#[test]
fn activity_errors_quote_the_original_declaration_without_the_generated_placement() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    run(root, &["new", "counter", "--template", "activity"], true);
    let file = root.join("counter/widget.yaml");
    let original = fs::read_to_string(&file).unwrap();
    let broken = original.replace("default: 1", "default: 15");
    fs::write(&file, &broken).unwrap();
    let output = run(root, &["check", "counter"], false);
    let message = String::from_utf8(output.stderr).unwrap();
    assert!(
        message.contains("8 │") && message.contains("default: 15"),
        "{message}"
    );
    assert!(!message.contains("islands["), "{message}");
    let snapshot = pleat::widget_snapshot(&file);
    fs::write(&file, original).unwrap();
    let excerpt = snapshot.inspection.excerpt.unwrap();
    assert_eq!(excerpt.line, 8);
    assert_eq!(excerpt.text, broken.lines().nth(7).unwrap());
}

#[test]
fn standalone_files_include_missing_declared_icons_and_preview_omits_choice_catalogues() {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path();
    let mut body = String::from(
        "icon: ./missing.svg\nactive_icon: ./absent.png\naction: [echo]\nsettings:\n  mode:\n    type: choice\n    default: a0\n    options:\n",
    );
    for i in 0..950 {
        body.push_str(&format!("      a{i}: {}\n", "A".repeat(145)));
    }
    fs::write(root.join("demo.yaml"), body).unwrap();
    let output = run(root, &["check", "demo.yaml"], true);
    let text = String::from_utf8(output.stdout).unwrap();
    for file in ["missing.svg", "absent.png"] {
        assert!(text.contains(&format!("{file} (optional icon missing)")));
    }
    let output = run(
        root,
        &["check", "demo.yaml", "--json", "--runtime-report"],
        true,
    );
    let report: Value = serde_json::from_slice(&output.stdout).unwrap();
    assert!(report.get("declarations").is_none());
    assert_eq!(report["config"]["widgets"][0]["settings"]["mode"], "a0");
    assert!(output.stdout.len() < 131072);
}

#[test]
fn creation_never_prompts_in_a_pipe() {
    let dir = tempfile::tempdir().unwrap();
    let output = run(dir.path(), &["new"], false);
    assert_eq!(output.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&output.stderr).contains("directory"));
    assert!(output.stdout.is_empty());
    for flags in [
        &["--template", "popup"][..],
        &["--json"],
        &["--config", "example.yaml"],
        &["--profile", "base"],
        &["--runtime-report"],
    ] {
        let output = run(dir.path(), &[&["new"][..], flags].concat(), false);
        assert_eq!(output.status.code(), Some(2), "{flags:?}");
        assert!(output.stdout.is_empty());
    }
    let explicit = run(dir.path(), &["new", "example", "--json"], false);
    assert_eq!(explicit.status.code(), Some(1));
    assert!(dir.path().read_dir().unwrap().next().is_none());

    let output = run(
        dir.path(),
        &["new", "reading-note", "--template", "popup"],
        true,
    );
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(text.contains("Panel.qml") && text.contains("widget preview"));
    assert!(!text.contains("Preview now?"));
}

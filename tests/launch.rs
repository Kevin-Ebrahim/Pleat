use serde_json::Value;
use std::{fs, os::unix::fs::symlink, path::Path, process::Command};

const BINARY: &str = env!("CARGO_BIN_EXE_pleat");

// Link on the same filesystem so concurrent subprocesses cannot inherit a
// writable descriptor to an executable another test is about to launch.
fn fixture() -> tempfile::TempDir {
    tempfile::tempdir_in(Path::new(BINARY).parent().unwrap()).unwrap()
}

fn isolated(executable: &Path, home: &Path) -> Command {
    let mut command = Command::new(executable);
    command
        .current_dir(home)
        .env_clear()
        .env("HOME", home)
        .env("PATH", home);
    command
}

fn fake_qs(home: &Path, script: &str) {
    use std::os::unix::fs::PermissionsExt;
    let qs = home.join("qs");
    fs::write(&qs, format!("#!/bin/sh\n{script}\n")).unwrap();
    fs::set_permissions(qs, fs::Permissions::from_mode(0o755)).unwrap();
}

#[test]
fn confirmations_stay_with_the_original_instance() {
    let dir = fixture();
    let root = dir.path();
    let binary = root.join("pleat");
    fs::hard_link(BINARY, &binary).unwrap();
    fs::create_dir(root.join("ui")).unwrap();
    for name in ["ui/shell.qml", "ui/qmldir"] {
        fs::write(root.join(name), "").unwrap();
    }
    fake_qs(
        root,
        r#"
echo "$*" >> calls
case "$1" in
    list)
        id=first
        if [ -f replaced ]; then id=second; fi
        printf '[{"id":"%s","config_path":"%s/ui/shell.qml"}]' "$id" "$PWD" ;;
    kill) echo changed > replaced ;;
    ipc)
        case "$6" in
          requestReload) echo changed > replaced; echo session/1 ;;
          reloadResult) read -r result < reply; echo "$result" ;;
        esac ;;
esac"#,
    );
    let run = |action: &str| isolated(&binary, root).arg(action).output().unwrap();
    fs::write(root.join("reply"), r#"{"state":"unchanged","revision":3}"#).unwrap();
    let output = run("reload");
    assert!(output.status.success(), "{output:?}");
    let log = fs::read_to_string(root.join("calls")).unwrap();
    assert_eq!(log.matches("list ").count(), 1, "{log}");
    assert!(
        log.contains(&format!("list -p {}/ui --json", root.display())),
        "{log}"
    );
    assert!(
        log.contains("ipc --id first call pleat reloadResult session/1"),
        "{log}"
    );
    fs::remove_file(root.join("replaced")).unwrap();
    let stopped = run("stop");
    assert!(stopped.status.success(), "{stopped:?}");
    assert!(
        fs::read_to_string(root.join("calls"))
            .unwrap()
            .contains("kill --id first")
    );
    for reply in [
        r#"{"state":"applied"}"#,
        r#"{"state":"applied","revision":4,"details":[{"action":"Added"}]}"#,
        r#"{"state":"applied","revision":4,"details":[{"action":"Updated","id":"reps","settings":[{"key":"increment"}]}]}"#,
        r#"{"state":"rejected","error":"bad input"}"#,
        r#"{"state":"unchanged","revision":0}"#,
        r#"{"state":"failed","error":"validator exited"}"#,
        r#"{"state":"expired"}"#,
        r#"{"state":"restarted"}"#,
        r#"{"state":"superseded"}"#,
    ] {
        fs::write(root.join("reply"), reply).unwrap();
        let out = run("reload");
        assert!(
            !out.status.success() && out.stdout.is_empty(),
            "{reply}: {out:?}"
        );
    }
}

#[test]
fn launcher_preserves_quickshell_diagnostics_when_confirmation_fails() {
    let dir = fixture();
    let root = dir.path();
    fs::write(root.join("layout.yaml"), "islands: []").unwrap();
    let failure = |action: &str| {
        let mut cmd = isolated(Path::new(BINARY), root);
        if action == "start" {
            cmd.args(["--config", "layout.yaml"]);
        }
        let out = cmd.arg(action).output().unwrap();
        assert!(!out.status.success() && out.stdout.is_empty(), "{out:?}");
        String::from_utf8(out.stderr).unwrap()
    };
    assert!(failure("start").contains("put qs on PATH"));
    fake_qs(
        root,
        r#"
case "$1" in
    list) if [ -f attempted ]; then echo 'discovery failed'; exit 1; fi; echo '[]' ;;
    -d) echo attempted > attempted
        echo '@shell.qml[2:8]: Unexpected token'
        echo 'Failed to load configuration' >&2 ;;
esac"#,
    );
    let message = failure("start");
    for detail in [
        "@shell.qml[2:8]",
        "Failed to load configuration",
        "discovery failed",
    ] {
        assert!(message.contains(detail), "{message}");
    }
    fake_qs(
        root,
        r#"
case "$1" in
    list) printf '[{"id":"local","config_path":"%s/shell.qml"}]' "$3" ;;
    kill|ipc) echo 'error from stdout'; echo 'error from stderr' >&2; exit 1 ;;
esac"#,
    );
    for action in ["stop", "reload"] {
        let message = failure(action);
        assert!(
            message.contains("error from stdout") && message.contains("error from stderr"),
            "{message}"
        );
    }
}

#[test]
fn loose_binary_reports_missing_resources() {
    let dir = fixture();
    let binary = dir.path().join("pleat");
    fs::hard_link(BINARY, &binary).unwrap();
    let result = isolated(&binary, dir.path()).arg("check").output().unwrap();
    assert!(!result.status.success(), "{result:?}");
    assert!(
        String::from_utf8_lossy(&result.stderr).contains("ui/shell.qml"),
        "{result:?}"
    );
}

#[test]
fn moved_checkout_and_package_use_their_own_defaults_and_shell() {
    let dir = fixture();
    let root = dir.path().join("moved tree");
    fs::create_dir_all(root.join("target/release")).unwrap();
    fs::create_dir_all(root.join("config/widgets")).unwrap();
    fs::create_dir(root.join("ui")).unwrap();
    for name in ["ui/shell.qml", "ui/qmldir", "Cargo.toml"] {
        fs::write(root.join(name), "").unwrap();
    }
    let layout = root.join("config/pleat.yaml");
    fs::write(&layout, "islands: [{widgets: [local]}]").unwrap();
    fs::write(root.join("config/widgets/local.yaml"), "source: network").unwrap();
    use std::os::unix::fs::PermissionsExt;
    let qs = dir.path().join("qs");
    let calls = dir.path().join("calls");
    fs::write(&qs, r#"#!/bin/sh
echo "$*" >> calls
case "$*" in
    list*) if [ -f launched ]; then read -r shell < launched; printf '[{"id":"active","config_path":"%s/shell.qml"}]' "$shell"; else echo '[]'; fi ;;
    -d*) printf '%s' "$PLEAT_SNAPSHOT" > snapshot; echo "$PLEAT_LAUNCH" > launch; echo "$4" > launched ;;
    *summary) read -r launch < launch; printf '{"launch":"%s","screen":"test","profile":"base","revision":1,"path":"/running.yaml","count":2,"error":""}' "$launch" ;;
    *requestReload) echo test/1 ;;
    *reloadResult*) echo '{"state":"unchanged","revision":1}' ;;
    *) echo "$*" ;;
esac
"#).unwrap();
    fs::set_permissions(&qs, fs::Permissions::from_mode(0o755)).unwrap();
    for name in ["target/release/pleat", "pleat"] {
        let binary = root.join(name);
        fs::hard_link(BINARY, &binary).unwrap();
        let run = |args: &[&str]| {
            let out = isolated(&binary, dir.path()).args(args).output().unwrap();
            assert!(out.status.success(), "{out:?}");
            String::from_utf8(out.stdout).unwrap()
        };
        let snapshot: Value = serde_json::from_str(&run(&["check", "--json"])).unwrap();
        assert_eq!(snapshot["path"], layout.to_str().unwrap());
        assert_eq!(snapshot["config"]["widgets"][0]["id"], "local");
        let shell = root.join("ui");
        let report: Value =
            serde_json::from_str(&run(&["check", "--json", "--runtime-report"])).unwrap();
        assert!(run(&["start"]).contains("Started Pleat on test"));
        let launched: Value =
            serde_json::from_slice(&fs::read(dir.path().join("snapshot")).unwrap()).unwrap();
        assert_eq!(launched, report);
        assert_eq!(launched["instances"]["local"]["definition"], "local");
        assert!(run(&["start"]).contains("already running"));
        let with_env = |args: &[&str]| {
            isolated(&binary, dir.path())
                .env("PLEAT_PROFILE", "missing")
                .args(args)
                .output()
                .unwrap()
        };
        let missing = with_env(&["start"]);
        assert_eq!(missing.status.code(), Some(1));
        assert!(String::from_utf8_lossy(&missing.stderr).contains("missing"));
        assert!(with_env(&["start", "--profile", "base"]).status.success());
        let invalid = isolated(&binary, dir.path())
            .args(["start", "--config", "missing.yaml"])
            .output()
            .unwrap();
        assert_eq!(invalid.status.code(), Some(1));
        assert!(String::from_utf8_lossy(&invalid.stderr).contains("missing.yaml"));
        assert!(run(&["reload"]).contains("revision 1"));
        let log = fs::read_to_string(&calls).unwrap();
        assert!(log.contains(&format!("-d -n -p {}", shell.display())));
        assert_eq!(log.matches("-d -n").count(), 1);
        assert!(log.contains("ipc --id active call pleat requestReload"));
        fs::remove_file(dir.path().join("launched")).unwrap();
        for (command, method) in [
            ("volume-up", "volumeUp"),
            ("volume-down", "volumeDown"),
            ("toggle-mute", "toggleMute"),
            ("brightness-up", "brightnessUp"),
            ("brightness-down", "brightnessDown"),
        ] {
            fs::write(&calls, "").unwrap();
            let expected = format!("ipc -p {} call pleat {method}\n", shell.display());
            assert_eq!(run(&[command]), expected);
            assert_eq!(fs::read_to_string(&calls).unwrap(), expected);
        }
    }
}

#[test]
fn catalogue_uses_the_active_layout_before_and_after_init() {
    let dir = tempfile::tempdir().unwrap();
    let home = dir.path();
    let widgets = home.join(".config/pleat/widgets");
    fs::create_dir_all(&widgets).unwrap();
    let personal = widgets.join("audio.yaml");
    fs::write(&personal, "source: timer").unwrap();
    fs::write(widgets.join("spare.yaml"), "source: timer").unwrap();
    let human = |args: &[&str]| {
        let out = isolated(Path::new(BINARY), home)
            .args(args)
            .output()
            .unwrap();
        assert!(out.status.success(), "{out:?}");
        String::from_utf8(out.stdout).unwrap()
    };
    let read = |command: &str| -> Value {
        let out = isolated(Path::new(BINARY), home)
            .args([command, "--json"])
            .output()
            .unwrap();
        assert!(out.status.success(), "{out:?}");
        serde_json::from_slice(&out.stdout).unwrap()
    };
    fn audio(rows: &Value) -> &Value {
        rows.as_array()
            .unwrap()
            .iter()
            .find(|w| w["id"] == "audio")
            .unwrap()
    }
    let check_audio = |initialized| {
        let checked = read("check");
        let listed = read("widgets");
        let entry = audio(&listed);
        assert_eq!(entry["placed"], true);
        assert_eq!(&entry["settings"], audio(&checked["config"]["widgets"]));
        assert_eq!(entry["path"] == personal.to_str().unwrap(), initialized);
        let detail = human(&["widget", "show", "audio"]);
        assert_eq!(
            detail.contains("~/.config/pleat/widgets/audio.yaml"),
            initialized,
            "{detail}"
        );
        let spare = human(&["widgets", "show", "spare"]);
        assert!(
            spare.contains("~/.config/pleat/widgets/spare.yaml"),
            "{spare}"
        );
        let catalogue = human(&["widgets"]);
        assert!(
            catalogue.contains("Local definitions\n  spare") && !catalogue.contains("widgets/"),
            "{catalogue}"
        );
    };
    check_audio(false);
    let out = isolated(Path::new(BINARY), home)
        .arg("init")
        .output()
        .unwrap();
    assert!(out.status.success(), "{out:?}");
    check_audio(true);
}

#[test]
fn oversized_launch_snapshot_explains_the_environment_limit() {
    let dir = tempfile::tempdir().unwrap();
    fake_qs(dir.path(), "echo '[]'");
    let layout = dir.path().join("large.yaml");
    fs::write(
        &layout,
        format!(
            "islands: [{{widgets: [network]}}]\nwidgets: {{network: {{label: '{}'}}}}",
            "a".repeat(160_000)
        ),
    )
    .unwrap();
    let mut cmd = isolated(Path::new(BINARY), dir.path());
    cmd.arg("--config").arg(layout);
    let check = cmd.arg("check").output().unwrap();
    assert!(check.status.success(), "{check:?}");
    for action in ["run", "start"] {
        let result = isolated(Path::new(BINARY), dir.path())
            .args([action, "--config", "large.yaml"])
            .output()
            .unwrap();
        assert!(!result.status.success());
        assert!(
            String::from_utf8_lossy(&result.stderr).contains("PLEAT_SNAPSHOT"),
            "{result:?}"
        );
    }
}

#[test]
fn missing_defaults_preserve_recovery_commands_and_the_error_snapshot() {
    let dir = fixture();
    let root = dir.path();
    let shell = root.join("ui");
    fs::create_dir(&shell).unwrap();
    for name in ["shell.qml", "qmldir"] {
        fs::write(shell.join(name), "").unwrap();
    }
    let binary = root.join("pleat");
    fs::hard_link(BINARY, &binary).unwrap();
    use std::os::unix::fs::PermissionsExt;
    let qs = root.join("qs");
    fs::write(
        &qs,
        r#"#!/bin/sh
case "$1" in
    list) if [ -f broken ]; then echo "bad list"; elif [ -f stopped ]; then echo "[]"; else printf '[{"id":"running","config_path":"%s/ui/shell.qml"}]' "$PWD"; fi ;;
    kill) echo "$*" > stopped ;;
    *) echo "$*" ;;
esac
"#,
    )
    .unwrap();
    fs::set_permissions(&qs, fs::Permissions::from_mode(0o755)).unwrap();
    let run = |args: &[&str]| isolated(&binary, root).args(args).output().unwrap();
    for (command, expected) in [
        ("status", "ipc --id running call pleat status"),
        ("stop", "Stopped Pleat."),
    ] {
        let out = run(&[command]);
        assert!(out.status.success(), "{out:?}");
        assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), expected);
    }
    for args in [["status", "--json"], ["--json", "status"]] {
        assert_eq!(run(&args).stdout, run(&["status"]).stdout);
    }
    for command in ["stop", "reload"] {
        assert_eq!(run(&[command]).status.code(), Some(255));
    }
    fs::write(root.join("broken"), "").unwrap();
    let failed = run(&["stop"]);
    assert!(!failed.status.success());
    assert!(!String::from_utf8_lossy(&failed.stdout).contains("Stopped Pleat"));
    fs::create_dir(root.join("config")).unwrap();
    let layout = root.join("config/pleat.yaml");
    let out = run(&["check", "--json"]);
    assert!(!out.status.success());
    let snapshot: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(snapshot["path"], layout.to_str().unwrap());
    assert!(snapshot["error"].as_str().unwrap().contains("pleat.yaml"));
    assert!(
        snapshot["watch"]
            .as_array()
            .unwrap()
            .contains(&snapshot["path"])
    );
    fs::write(layout, "islands: []").unwrap();
    assert!(run(&["check"]).status.success());
}

#[test]
fn checkout_launcher_follows_symlinks_from_path() {
    // Keep the hard link on the launcher's filesystem even with a separate target dir.
    let dir = tempfile::tempdir_in(env!("CARGO_MANIFEST_DIR")).unwrap();
    let checkout = dir.path().join("my checkout");
    fs::create_dir_all(checkout.join("target/release")).unwrap();
    fs::hard_link("pleat", checkout.join("pleat")).unwrap();
    symlink("/bin/echo", checkout.join("target/release/pleat")).unwrap();
    symlink("my checkout/pleat", dir.path().join("pleat")).unwrap();
    let out = Command::new("pleat")
        .current_dir("/")
        .env(
            "PATH",
            std::env::join_paths([dir.path(), Path::new("/usr/bin")]).unwrap(),
        )
        .args(["check", "--config", "my layout.yaml"])
        .output()
        .unwrap();
    assert!(out.status.success(), "{out:?}");
    assert_eq!(out.stdout, b"check --config my layout.yaml\n");
}

#[test]
fn edit_initialises_the_personal_layout_once_and_passes_a_single_path() {
    let home = fixture();
    let dir = home.path().join("user files");
    let file = dir.join("pleat/pleat.yaml");
    let run = |action| {
        let result = isolated(Path::new(BINARY), home.path())
            .env("XDG_CONFIG_HOME", &dir)
            .env("EDITOR", "/bin/echo --wait")
            .arg(action)
            .output()
            .unwrap();
        assert!(result.status.success(), "{result:?}");
        String::from_utf8(result.stdout).unwrap()
    };
    assert_eq!(run("edit"), format!("--wait {}\n", file.display()));
    assert_eq!(
        fs::read(&file).unwrap(),
        fs::read("config/pleat.yaml").unwrap()
    );
    fs::write(&file, "islands: []").unwrap();
    run("init");
    run("edit");
    assert_eq!(fs::read_to_string(file).unwrap(), "islands: []");
}

#[test]
fn install_checks_the_bundle_with_base_and_preserves_the_personal_profile() {
    let dir = fixture();
    let home = dir.path();
    let config = home.join(".config/pleat");
    fs::create_dir_all(&config).unwrap();
    fs::write(
        config.join("pleat.yaml"),
        "islands: []\nprofiles: {laptop: laptop.yaml}",
    )
    .unwrap();
    let install = || {
        isolated(Path::new(BINARY), home)
            .env("PLEAT_PROFILE", "laptop")
            .arg("install")
            .output()
            .unwrap()
    };
    let profile = config.join("laptop.yaml");
    fs::write(&profile, "bar: {height: 40}").unwrap();
    let first = install();
    assert!(first.status.success(), "{first:?}");
    fs::write(&profile, "invalid: [").unwrap();
    let replacement = install();
    assert!(!replacement.status.success());
    assert!(
        String::from_utf8_lossy(&replacement.stderr).contains("personal layout failed validation")
    );
    fs::write(profile, "bar: {height: 40}").unwrap();
    let repaired = install();
    assert!(repaired.status.success(), "{repaired:?}");
}

#[test]
fn widget_skill_follows_the_managed_installation_and_leaves_other_skills_alone() {
    let dir = fixture();
    let home = dir.path();
    let link = home.join(".agents/skills/pleat-widget");
    let binary = home.join(".local/bin/pleat");
    let install = || {
        isolated(Path::new(BINARY), home)
            .arg("install")
            .output()
            .unwrap()
    };
    let run = |args: &[&str]| {
        isolated(&binary, home)
            .args(args)
            .output()
            .unwrap()
            .status
            .success()
    };
    assert!(install().status.success());
    assert!(!link.is_symlink());
    assert!(run(&["skill", "install"]));
    assert!(run(&["skill", "install"]));
    let bundled = home.join(".local/lib/pleat/config/skills/pleat-widget");
    assert_eq!(link.read_link().unwrap(), bundled);
    let entry = link.join("SKILL.md");
    let contents = fs::read_to_string(&entry).unwrap();
    fs::write(&entry, "previous release").unwrap();
    assert!(install().status.success());
    assert_eq!(fs::read_to_string(&entry).unwrap(), contents);
    assert!(run(&["skill", "remove"]));
    assert!(!link.is_symlink() && bundled.is_dir());
    assert!(run(&["skill", "remove"]));
    assert!(run(&["skill", "install"]));
    assert!(run(&["uninstall"]));
    assert!(!link.is_symlink());

    assert!(install().status.success());
    symlink("other", &link).unwrap();
    assert!(!run(&["skill", "install"]));
    assert!(!run(&["skill", "remove"]));
    assert!(run(&["uninstall"]));
    assert_eq!(link.read_link().unwrap(), Path::new("other"));
}

#[test]
fn managed_installation_preserves_personal_files_and_refuses_conflicts() {
    let dir = fixture();
    let home = dir.path();
    let link = home.join(".local/bin/pleat");
    let app = home.join(".local/lib/pleat");
    let run = |binary: &Path, action: &str| {
        isolated(binary, home)
            .env("XDG_DATA_HOME", home.join("data"))
            .arg(action)
            .output()
            .unwrap()
    };
    let install = || run(Path::new(BINARY), "install");
    fs::create_dir_all(link.parent().unwrap()).unwrap();
    fs::write(&link, "unrelated").unwrap();
    assert!(!install().status.success());
    assert_eq!(fs::read_to_string(&link).unwrap(), "unrelated");
    fs::remove_file(&link).unwrap();
    let first = install();
    assert!(first.status.success(), "{first:?}");
    assert_eq!(link.canonicalize().unwrap(), app.join("pleat"));
    assert!(!home.join("data/pleat").exists());
    assert!(run(&link, "check").status.success());
    let personal = home.join(".config/pleat/pleat.yaml");
    assert!(!personal.exists());
    assert!(run(&link, "init").status.success());
    let old = app.join("ui/previous.qml");
    fs::write(&old, "").unwrap();
    fs::write(&personal, "invalid: [").unwrap();
    assert!(!install().status.success());
    assert!(old.exists());
    fs::write(&personal, "islands: []").unwrap();
    assert!(install().status.success());
    assert!(!old.exists());
    let sibling = home.join(".local/lib/other");
    fs::write(&sibling, "").unwrap();
    assert!(run(&link, "uninstall").status.success());
    assert!(!link.is_symlink() && !app.exists());
    assert!(sibling.exists());
    assert_eq!(fs::read_to_string(personal).unwrap(), "islands: []");
}

#[test]
fn migrate_newest_valid_widget_state_once_without_replacing_preferences() {
    use std::time::{Duration, UNIX_EPOCH};

    let dir = fixture();
    let home = dir.path();
    symlink("/bin/true", home.join("qs")).unwrap();
    let base = home.join("custom state");
    let root = base.join("pleat");
    let legacy = base.join("quickshell/by-shell");
    let save = |name: &str, value: &str, seconds| {
        let path = legacy.join(name);
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(&path, format!("[General]\n{value}\n")).unwrap();
        fs::File::open(path)
            .unwrap()
            .set_modified(UNIX_EPOCH + Duration::from_secs(seconds))
            .unwrap();
    };
    save("a/media-queue.ini", "swipeSeen=false", 10);
    save("b/media-queue.ini", "swipeSeen=true", 20);
    save("c/media-queue.ini", "swipeSeen=false", 20);
    save("d/media-queue.ini", "swipeSeen=broken", 30);
    let clock = r#"session="{\"zone\":\"UTC\",\"swappedFor\":\"\"}""#;
    save(
        "a/time-clock-bar.clock.ini",
        &format!("{clock}\nspec=@Variant(old)"),
        10,
    );
    save("b/time-clock-bar.clock.ini", "spec=@Variant(new)", 20);
    save("c/time-clock-bar.clock.ini", "session=invalid", 30);
    save("a/time-clock-other.ini", clock, 10);
    save(
        "a/notifications-inbox.ini",
        r#"seen="{\"time\":10,\"keys\":[\"message\"]}""#,
        10,
    );
    save("a/unrelated.ini", "temperature=4500", 10);
    save(
        "a/screen-brightness.ini",
        "device=test/100\nremember=true\nidleMinutes=3\nac=70\nbattery=40\nrestore=-1",
        10,
    );
    save(
        "a/warm.ini",
        "daily=true\nstart=1200\nend=420\ntemperature=4100\npauseUntil=0\noverrideUntil=0\nmanualOn=false",
        10,
    );
    symlink(legacy.join("a/warm.ini"), legacy.join("a/link.ini")).unwrap();
    fs::create_dir_all(root.join("clock")).unwrap();
    let other = root.join("clock/other.ini");
    fs::write(&other, "existing").unwrap();

    let run = |action: &str| {
        let result = isolated(Path::new(BINARY), home)
            .env("XDG_STATE_HOME", &base)
            .arg(action)
            .output()
            .unwrap();
        assert!(result.status.success(), "{result:?}");
        String::from_utf8(result.stderr).unwrap()
    };
    let hint = root.join("media-queue.ini");
    run("check");
    assert!(!hint.exists());
    let report = run("run");
    assert!(report.contains("b/media-queue.ini"), "{report}");
    assert_eq!(
        fs::read_to_string(&hint).unwrap(),
        "[General]\nswipeSeen=true\n"
    );
    assert_eq!(
        fs::read_to_string(root.join("clock/bar.clock.ini")).unwrap(),
        format!("[General]\n{clock}\n")
    );
    assert_eq!(fs::read_to_string(&other).unwrap(), "existing");
    assert!(root.join("notifications/inbox.ini").exists());
    assert!(root.join("brightness/screen.ini").exists());
    assert!(root.join("night-light/warm.ini").exists());
    assert!(!root.join("night-light/unrelated.ini").exists());
    assert!(!root.join("night-light/link.ini").exists());
    assert!(!home.join(".local/state/pleat").exists());

    fs::remove_file(&hint).unwrap();
    assert!(!run("run").contains("conflicting"));
    assert!(!hint.exists());
    assert_eq!(
        fs::read_to_string(legacy.join("b/media-queue.ini")).unwrap(),
        "[General]\nswipeSeen=true\n"
    );
}

#[test]
fn permission_denied_retries_only_unfinished_imports() {
    use std::os::unix::fs::PermissionsExt;
    let dir = fixture();
    let home = dir.path();
    symlink("/bin/true", home.join("qs")).unwrap();
    let base = home.join(".local/state");
    let legacy = base.join("quickshell/by-shell");
    let shell = legacy.join("old");
    fs::create_dir_all(&shell).unwrap();
    let hint = shell.join("media-queue.ini");
    fs::write(&hint, "[General]\nswipeSeen=true\n").unwrap();
    fs::write(
        shell.join("time-clock-clock.ini"),
        "[General]\nsession=\"{\\\"zone\\\":\\\"UTC\\\",\\\"swappedFor\\\":\\\"\\\"}\"\n",
    )
    .unwrap();
    let run = || {
        isolated(Path::new(BINARY), home)
            .arg("run")
            .output()
            .unwrap()
    };
    let older = legacy.join("older/media-queue.ini");
    fs::create_dir_all(older.parent().unwrap()).unwrap();
    fs::write(&older, "[General]\nswipeSeen=false\n").unwrap();
    fs::File::open(&older)
        .unwrap()
        .set_modified(std::time::UNIX_EPOCH)
        .unwrap();
    for path in [&legacy, &shell, &hint] {
        let permissions = path.metadata().unwrap().permissions();
        fs::set_permissions(path, fs::Permissions::from_mode(0o000)).unwrap();
        let denied = fs::File::open(path).is_err();
        let result = run();
        fs::set_permissions(path, permissions).unwrap();
        if !denied {
            return;
        }
        assert!(result.status.success(), "{result:?}");
        assert!(!base.join("pleat/media-queue.ini").exists());
    }
    let clock = base.join("pleat/clock/clock.ini");
    fs::remove_file(&clock).unwrap();
    assert!(run().status.success());
    assert_eq!(
        fs::read_to_string(base.join("pleat/media-queue.ini")).unwrap(),
        "[General]\nswipeSeen=true\n"
    );
    assert!(!clock.exists());
}

#[test]
fn modular_init_matches_the_default_and_preserves_existing_files() {
    let home = fixture();
    let root = home.path();
    let run = |args: &[&str]| {
        isolated(Path::new(BINARY), root)
            .args(args)
            .output()
            .unwrap()
    };
    let config = |args: &[&str]| {
        let result = run(args);
        assert!(result.status.success(), "{result:?}");
        serde_json::from_slice::<Value>(&result.stdout).unwrap()["config"].clone()
    };
    let default = config(&["check", "--json"]);
    for invalid in ["custom/pleat.yaml/", "custom/pleat.yaml/."] {
        assert!(
            !run(&["init", "--modular", "--config", invalid])
                .status
                .success()
        );
        assert!(!root.join("custom/parts").exists());
    }
    let init = ["init", "--modular", "--config", "custom/pleat.yaml"];
    let result = run(&init);
    assert!(result.status.success(), "{result:?}");
    assert_eq!(
        config(&["check", "--json", "--config", "custom/pleat.yaml"]),
        default
    );
    let entry = root.join("custom/pleat.yaml");
    let part = root.join("custom/parts/bar.yaml");
    fs::write(&entry, "islands: []").unwrap();
    fs::write(&part, "custom").unwrap();
    assert!(run(&init).status.success());
    assert_eq!(fs::read_to_string(entry).unwrap(), "islands: []");
    assert!(
        !run(&["init", "--modular", "--config", "custom/other.yaml"])
            .status
            .success()
    );
    assert!(!root.join("custom/other.yaml").exists());
    assert_eq!(fs::read_to_string(part).unwrap(), "custom");
}

#[test]
fn help_matches_the_command() {
    for (args, expected) in [
        ("status", [false, false, true]),
        ("reload", [false, false, false]),
        ("check", [true, true, true]),
        ("start", [true, true, false]),
        ("widget preview", [false, false, false]),
        ("widget check", [false, false, true]),
        ("widget install", [true, false, false]),
        ("widget show", [true, true, false]),
        ("widgets show", [true, true, false]),
        ("widget list", [true, false, true]),
    ] {
        let result = Command::new(BINARY)
            .args(args.split_whitespace())
            .arg("--help")
            .output()
            .unwrap();
        let help = String::from_utf8(result.stdout).unwrap();
        assert!(
            result.status.success(),
            "{result:?}",
            result = result.stderr
        );
        assert_eq!(
            ["--config", "--profile", "--json"].map(|flag| help.contains(flag)),
            expected,
            "{help}"
        );
        assert_eq!(
            help.contains("--set "),
            matches!(args, "widget preview" | "widget check"),
            "{help}"
        );
        for flag in ["--unused", "--modified"] {
            assert_eq!(help.contains(flag), args == "widget list", "{help}");
        }
        assert!(!help.contains('\x1b'));
    }
}

#[test]
fn global_flags_follow_the_selected_command() {
    let dir = fixture();
    let run = |args: &[&str]| {
        isolated(Path::new(BINARY), dir.path())
            .args(args)
            .output()
            .unwrap()
    };
    let root = run(&["--help"]);
    assert!(String::from_utf8_lossy(&root.stdout).contains("widget list"));
    for args in [
        &["--json", "widget", "list"][..],
        &["widget", "--json", "list"],
        &["widget", "list", "--json"],
    ] {
        let output = run(args);
        assert!(output.status.success(), "{output:?}");
        assert_eq!(output.stdout, b"[]\n");
    }
    for args in [
        &["--config", "unused", "schema", "layout"][..],
        &["widget", "--profile", "base", "list"],
        &["widget", "preview", ".", "--json"],
        &["widget", "show", "timer", "--json"],
        &["--json", "widgets", "show", "timer"],
        &["reload", "--json"],
    ] {
        let output = run(args);
        assert!(!output.status.success());
        assert!(String::from_utf8_lossy(&output.stderr).contains("--"));
    }
    let literal = format!("/mnt{}/missing.yaml", dir.path().display());
    let error = run(&["check", "--config", &literal]);
    assert!(String::from_utf8_lossy(&error.stderr).contains(&literal));
}

#[test]
fn lookup_honours_the_selected_profile_and_both_spellings() {
    let dir = fixture();
    let home = dir.path();
    fs::write(home.join("pleat.yaml"), "profiles: {desk: desk.yaml}\nislands: [{widgets: [study]}]\nwidgets: {study: {use: timer}}").unwrap();
    fs::write(home.join("desk.yaml"), "widgets: {study: {use: stopwatch}}").unwrap();
    let run = |args: &[&str]| {
        let out = isolated(Path::new(BINARY), home)
            .env("PLEAT_PROFILE", "desk")
            .args(args)
            .output()
            .unwrap();
        assert!(out.status.success() && out.stderr.is_empty(), "{out:?}");
        let text = String::from_utf8(out.stdout).unwrap();
        assert!(!text.contains('\x1b'));
        text
    };
    let desk = run(&["--config", "pleat.yaml", "widget", "show", "study"]);
    assert!(desk.contains("stopwatch"), "{desk}");
    assert_eq!(
        desk,
        run(&["widgets", "show", "study", "--config", "pleat.yaml"])
    );
    let base = run(&[
        "--profile",
        "base",
        "widgets",
        "--config",
        "pleat.yaml",
        "show",
        "study",
    ]);
    assert!(
        base.contains("timer") && !base.contains("stopwatch"),
        "{base}"
    );
}

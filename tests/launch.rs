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
    fs::write(&qs, "#!/bin/sh\necho \"$*\" >> calls\necho \"$*\"\n").unwrap();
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
        assert_eq!(run(&["start"]), format!("-d -n -p {}\n", shell.display()));
        assert_eq!(
            run(&["reload"]),
            format!("ipc -p {} call pleat reload\n", shell.display())
        );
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
fn oversized_launch_snapshot_explains_the_environment_limit() {
    let dir = tempfile::tempdir().unwrap();
    symlink("/bin/true", dir.path().join("qs")).unwrap();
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
    let result = isolated(Path::new(BINARY), dir.path())
        .args(["run", "--config", "large.yaml"])
        .output()
        .unwrap();
    assert!(!result.status.success());
    assert!(
        String::from_utf8_lossy(&result.stderr).contains("PLEAT_SNAPSHOT"),
        "{result:?}"
    );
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
    symlink("/bin/echo", root.join("qs")).unwrap();
    let run = |args: &[&str]| isolated(&binary, root).args(args).output().unwrap();
    let shell = shell.display();
    for (command, expected) in [
        ("status", format!("ipc -p {shell} call pleat status")),
        ("reload", format!("ipc -p {shell} call pleat reload")),
        ("stop", format!("kill -p {shell}")),
    ] {
        let out = run(&[command]);
        assert!(out.status.success(), "{out:?}");
        assert_eq!(String::from_utf8_lossy(&out.stdout).trim(), expected);
    }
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
    let dir = tempfile::tempdir().unwrap();
    let checkout = dir.path().join("my checkout");
    fs::create_dir_all(checkout.join("target/release")).unwrap();
    fs::copy("pleat", checkout.join("pleat")).unwrap();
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

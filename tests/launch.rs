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
        String::from_utf8_lossy(&result.stderr).contains("native/shell.qml"),
        "{result:?}"
    );
}

#[test]
fn moved_checkout_and_package_use_their_own_defaults_and_shell() {
    let dir = fixture();
    let root = dir.path().join("moved tree");
    fs::create_dir_all(root.join("target/release")).unwrap();
    fs::create_dir_all(root.join("config/widgets")).unwrap();
    fs::create_dir(root.join("native")).unwrap();
    for name in ["native/shell.qml", "native/qmldir", "Cargo.toml"] {
        fs::write(root.join(name), "").unwrap();
    }
    let layout = root.join("config/pleat.yaml");
    fs::write(&layout, "islands: [{widgets: [local]}]").unwrap();
    fs::write(root.join("config/widgets/local.yaml"), "source: network").unwrap();
    symlink("/bin/echo", dir.path().join("qs")).unwrap();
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
        let shell = root.join("native");
        assert_eq!(run(&["start"]), format!("-d -n -p {}\n", shell.display()));
        assert_eq!(
            run(&["reload"]),
            format!("ipc -p {} call pleat reload\n", shell.display())
        );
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

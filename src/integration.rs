use anyhow::{Context, Result, ensure};
use clap::ValueEnum;
use rustix::fs::{CWD, RenameFlags, renameat_with};
use std::{env, fs, path::Path, process::Command, thread, time::Duration};

#[derive(Clone, Copy, ValueEnum)]
pub enum Operation {
    Enable,
    Disable,
}

#[derive(Clone, Copy, ValueEnum)]
pub enum Target {
    OmarchyOsd,
}

const ID: &str = "pleat.osd";
const STOCK: &str = "omarchy.osd";
const MANIFEST: &str = include_str!("../integrations/omarchy-osd/manifest.json");
const PANEL: &str = include_str!("../integrations/omarchy-osd/PleatOsd.qml");

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct Plugin {
    id: String,
    enabled: bool,
    first_party: bool,
    cloned_from: String,
}

fn shell(args: &[&str]) -> Result<String> {
    // A rescan can briefly interrupt IPC. Only retry reads and idempotent setters.
    let mut retries = 4;
    loop {
        let output = Command::new("omarchy-shell")
            .args(args)
            .output()
            .context("could not run omarchy-shell")?;
        if output.status.success() {
            return Ok(String::from_utf8(output.stdout)?.trim().to_owned());
        }
        let stderr = String::from_utf8_lossy(&output.stderr);
        let transient = matches!(
            stderr.trim(),
            "omarchy-shell is not responding"
                | "omarchy-shell is not ready"
                | "omarchy-shell is not running"
        );
        if retries == 0 || !transient || args[0] != "shell" {
            anyhow::bail!("Omarchy Shell {} failed: {}", args[1], stderr.trim());
        }
        retries -= 1;
        thread::sleep(Duration::from_millis(100));
    }
}

fn plugins() -> Result<Vec<Plugin>> {
    serde_json::from_str(&shell(&["shell", "listPlugins"])?)
        .context("expected Omarchy Shell with plugin clone support")
}

fn active(plugins: &[Plugin], id: &str) -> bool {
    plugins.iter().any(|p| p.id == id && p.enabled)
}

fn wait_for_panel() -> Result<()> {
    for _ in 0..15 {
        if shell(&[ID, "ping"]).is_ok_and(|reply| reply == "ok") {
            return Ok(());
        }
        thread::sleep(Duration::from_millis(75));
    }
    anyhow::bail!("Omarchy could not load {ID}")
}

fn switch(enable: bool) -> Result<()> {
    let result = shell(&[
        "shell",
        "setPluginEnabled",
        ID,
        if enable { "true" } else { "false" },
    ])?;
    ensure!(result == "ok", "Omarchy could not switch {ID}: {result}");
    let list = plugins()?;
    ensure!(
        active(&list, ID) == enable && active(&list, STOCK) != enable,
        "Omarchy did not switch the on-screen display"
    );
    if enable {
        wait_for_panel()?;
    }
    Ok(())
}

fn legacy_panel(installed: &str, stock_url: &str) -> bool {
    if !installed.contains(stock_url) {
        return false;
    }
    // The display-routed plugin before microphone feedback had just the stock URL.
    let template = installed.replacen(stock_url, r#""@OMARCHY_OSD@""#, 1);
    if crate::release::checksum(template.as_bytes())
        == "sha256:5d5cd57754dc9960fae79bc78fd4dc5e1d8f569617c48c8276172673ee1acaa4"
    {
        return true;
    }
    // Restore the two placeholders before checking the original template (a4aeda9).
    let Some((_, args)) = installed.split_once(r#""qs", "ipc", "-p", "#) else {
        return false;
    };
    let Some((encoded, _)) = args.split_once(r#", "call", "pleat", "showOsd""#) else {
        return false;
    };
    let Ok(ui) = serde_json::from_str::<String>(encoded) else {
        return false;
    };
    if !Path::new(&ui).is_absolute() || !Path::new(&ui).ends_with("ui") {
        return false;
    }
    let template = template.replacen(encoded, r#""@PLEAT_SHELL@""#, 1);
    crate::release::checksum(template.as_bytes())
        == "sha256:150c7c9bfdf47d10e9e2b797858a7b1be1087f0f1714942a602cd52a12dcc23d"
}

pub fn manage(operation: Operation, target: Target) -> Result<()> {
    match target {
        Target::OmarchyOsd => omarchy_osd(operation),
    }
}

fn omarchy_osd(operation: Operation) -> Result<()> {
    let home = env::home_dir().context("could not locate your home directory")?;
    ensure!(home.is_absolute(), "HOME must be absolute");
    let parent = home.join(".config/omarchy/plugins");
    let dir = parent.join(ID);
    // Quickshell does not register qs.plugins.osd for external user plugins.
    let stock = Path::new(&env::var("OMARCHY_PATH").context("OMARCHY_PATH is not set")?)
        .join("shell/plugins/osd");
    let stock_url = serde_json::to_string(&format!("file://{}", stock.display()))?;
    let panel = PANEL.replace("\"@OMARCHY_OSD@\"", &stock_url);
    let files = [
        ("manifest.json", MANIFEST),
        ("PleatOsd.qml", panel.as_str()),
    ];
    let exists = dir.try_exists()?;
    let mut migrate = false;
    if exists {
        let manifest = dir.join("manifest.json");
        let qml = dir.join("PleatOsd.qml");
        ensure!(
            !dir.is_symlink()
                && fs::read_dir(&dir)?.count() == files.len()
                && manifest.symlink_metadata()?.is_file()
                && qml.symlink_metadata()?.is_file()
                && fs::read_to_string(manifest)? == MANIFEST,
            "{} was modified. Leaving it untouched",
            dir.display()
        );
        let installed = fs::read_to_string(qml)?;
        migrate = installed != panel;
        ensure!(
            !migrate || legacy_panel(&installed, &stock_url),
            "{} was modified. Leaving it untouched",
            dir.display()
        );
    }
    let list = plugins()?;
    ensure!(
        list.iter().any(|p| p.id == STOCK && p.first_party),
        "Omarchy's built-in on-screen display is missing"
    );
    if let Some(plugin) = list.iter().find(|p| p.id == ID && (p.enabled || exists)) {
        ensure!(
            exists && !plugin.first_party && plugin.cloned_from == STOCK,
            "another plugin already uses {ID}"
        );
    }
    match operation {
        Operation::Enable => {
            ensure!(
                stock.is_absolute() && stock.join("Osd.qml").is_file(),
                "cannot find the built-in Osd.qml in {}",
                stock.display()
            );
            if active(&list, ID) {
                if !migrate {
                    return wait_for_panel();
                }
                switch(false)?;
            } else {
                ensure!(
                    active(&list, STOCK)
                        && !list.iter().any(|p| p.enabled && p.cloned_from == STOCK),
                    "enable Omarchy's built-in on-screen display before enabling {ID}"
                );
            }
            if migrate {
                let stage = tempfile::NamedTempFile::new_in(&parent)?;
                fs::write(stage.path(), panel.as_bytes())?;
                stage.persist(dir.join("PleatOsd.qml"))?;
            } else if !exists {
                fs::create_dir_all(&parent)?;
                let stage = tempfile::tempdir_in(&parent)?;
                for (name, contents) in files {
                    fs::write(stage.path().join(name), contents)?;
                }
                renameat_with(CWD, stage.path(), CWD, &dir, RenameFlags::NOREPLACE)?;
            }
            // A rescan alone can reuse cached QML when the manifest is unchanged.
            shell(&[
                "shell",
                if migrate {
                    "reloadPlugins"
                } else {
                    "rescanPlugins"
                },
            ])?;
            for _ in 0..30 {
                if plugins()?
                    .iter()
                    .any(|p| p.id == ID && !p.first_party && p.cloned_from == STOCK)
                {
                    if let Err(error) = switch(true) {
                        switch(false).with_context(|| {
                            format!("{error:#}. Failed to restore Omarchy's on-screen display")
                        })?;
                        return Err(error);
                    }
                    if migrate {
                        // The previous panel also answers ping, even after reloadPlugins.
                        println!(
                            "Updated {ID}. Run omarchy-restart-shell once to load the new plugin."
                        );
                    } else {
                        println!("Enabled {ID}");
                    }
                    return Ok(());
                }
                thread::sleep(Duration::from_millis(75));
            }
            anyhow::bail!("Omarchy did not register {}", dir.display());
        }
        Operation::Disable => {
            if active(&list, ID) {
                switch(false)?;
            }
            if exists {
                for (name, _) in files {
                    fs::remove_file(dir.join(name))?;
                }
                fs::remove_dir(&dir)?;
                shell(&["shell", "rescanPlugins"])?;
            }
            println!("Disabled {ID}");
        }
    }
    Ok(())
}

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
    let output = Command::new("omarchy-shell")
        .args(args)
        .output()
        .context("could not run omarchy-shell")?;
    ensure!(
        output.status.success(),
        "Omarchy Shell {} failed: {}",
        args[1],
        String::from_utf8_lossy(&output.stderr).trim()
    );
    Ok(String::from_utf8(output.stdout)?.trim().to_owned())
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

pub fn manage(operation: Operation, target: Target, ui: &Path) -> Result<()> {
    match target {
        Target::OmarchyOsd => omarchy_osd(operation, ui),
    }
}

fn omarchy_osd(operation: Operation, ui: &Path) -> Result<()> {
    let home = env::home_dir().context("could not locate your home directory")?;
    ensure!(home.is_absolute(), "HOME must be absolute");
    let parent = home.join(".config/omarchy/plugins");
    let dir = parent.join(ID);
    // Quickshell does not register qs.plugins.osd for external user plugins.
    let stock = Path::new(&env::var("OMARCHY_PATH").context("OMARCHY_PATH is not set")?)
        .join("shell/plugins/osd");
    let panel = PANEL
        .replace(
            "\"@OMARCHY_OSD@\"",
            &serde_json::to_string(&format!("file://{}", stock.display()))?,
        )
        .replace("\"@PLEAT_SHELL@\"", &serde_json::to_string(ui)?);
    let files = [
        ("manifest.json", MANIFEST),
        ("PleatOsd.qml", panel.as_str()),
    ];
    let exists = dir.try_exists()?;
    if exists {
        ensure!(
            !dir.is_symlink()
                && fs::read_dir(&dir)?.count() == files.len()
                && files.iter().all(|(name, contents)| {
                    let file = dir.join(name);
                    !file.is_symlink() && fs::read_to_string(file).is_ok_and(|s| s == *contents)
                }),
            "{} was modified or belongs to another copy of Pleat. Leaving it untouched",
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
                return wait_for_panel();
            }
            ensure!(
                active(&list, STOCK) && !list.iter().any(|p| p.enabled && p.cloned_from == STOCK),
                "enable Omarchy's built-in on-screen display before enabling {ID}"
            );
            if !exists {
                fs::create_dir_all(&parent)?;
                let stage = tempfile::tempdir_in(&parent)?;
                for (name, contents) in files {
                    fs::write(stage.path().join(name), contents)?;
                }
                renameat_with(CWD, stage.path(), CWD, &dir, RenameFlags::NOREPLACE)?;
            }
            // Rescan returns before Omarchy has registered the panel.
            shell(&["shell", "rescanPlugins"])?;
            for _ in 0..30 {
                if plugins()?
                    .iter()
                    .any(|p| p.id == ID && !p.first_party && p.cloned_from == STOCK)
                {
                    if let Err(error) = switch(true) {
                        switch(false).context("failed to restore Omarchy's on-screen display")?;
                        return Err(error);
                    }
                    println!("Enabled {ID} for {}", ui.display());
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

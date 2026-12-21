use anyhow::{Context, Result};
use serde_json::{Value, json};
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
};

#[derive(Clone, Copy)]
enum Gallery {
    Screenshots,
    Videos,
    Wallpapers,
}

#[derive(serde::Serialize)]
struct Media {
    value: PathBuf,
    label: String,
    video: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    revision: Option<u128>,
    #[serde(skip)]
    modified: Option<std::time::SystemTime>,
}

fn files(directory: &Path, gallery: Gallery, dedicated: bool) -> Vec<Media> {
    let mut items = Vec::new();
    let Ok(entries) = fs::read_dir(directory) else {
        return items;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        let Some(name) = path.file_stem().and_then(|s| s.to_str()) else {
            continue;
        };
        if name.starts_with('.') || path.to_str().is_none() {
            continue;
        }
        let ext = path
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or_default()
            .to_ascii_lowercase();
        let video = match ext.as_str() {
            "mp4" | "m4v" | "mov" | "webm" | "mkv" | "avi" => true,
            "png" | "jpg" | "jpeg" | "webp" | "gif" | "bmp" => false,
            _ => continue,
        };
        match gallery {
            Gallery::Screenshots
                if video
                    || (!dedicated && !name.to_ascii_lowercase().starts_with("screenshot")) =>
            {
                continue;
            }
            Gallery::Videos if !video => continue,
            _ => (),
        }
        let Ok(metadata) = path.metadata() else {
            continue;
        };
        if !metadata.is_file() {
            continue;
        }
        let modified = metadata.modified().ok();
        items.push(Media {
            revision: if video || matches!(gallery, Gallery::Wallpapers) {
                modified
                    .and_then(|time| time.duration_since(std::time::UNIX_EPOCH).ok())
                    .map(|age| age.as_micros())
            } else {
                None
            },
            label: name.to_owned(),
            value: path,
            video,
            modified,
        });
    }
    items
}

fn captures(keys: &[&str], xdg: &str, default: &str, gallery: Gallery) -> Vec<Media> {
    let custom = keys
        .iter()
        .find_map(|k| env::var_os(k).filter(|v| !v.is_empty()));
    let mut items = if let Some(dir) = custom {
        files(Path::new(&dir), gallery, true)
    } else {
        let dir = pleat::xdg(xdg, default);
        let mut items = files(&dir, gallery, false);
        if matches!(gallery, Gallery::Screenshots) {
            for folder in ["Screenshots", "screenshots"] {
                items.extend(files(&dir.join(folder), gallery, true));
            }
        }
        items
    };
    items.sort_by(|a, b| (b.modified, &b.value).cmp(&(a.modified, &a.value)));
    items
}

fn swatches(path: &Path) -> Vec<String> {
    let Ok(contents) = fs::read_to_string(path.join("colors.toml")) else {
        return vec![];
    };
    let Ok(colors) = toml::from_str::<Value>(&contents) else {
        return vec![];
    };
    ["accent", "red", "yellow", "green"]
        .into_iter()
        .filter_map(|name| colors[name].as_str())
        .filter(|s| {
            s.len() == 7 && s.starts_with('#') && s[1..].bytes().all(|b| b.is_ascii_hexdigit())
        })
        .map(str::to_owned)
        .collect()
}

fn themes(user: &Path) -> Vec<Value> {
    let Ok(output) = Command::new("omarchy-theme-list").arg("--folders").output() else {
        return vec![];
    };
    if !output.status.success() {
        return vec![];
    }
    let installed = env::var_os("OMARCHY_PATH")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("/usr/share/omarchy"))
        .join("themes");
    String::from_utf8_lossy(&output.stdout)
        .lines()
        .filter(|id| !id.is_empty() && !id.contains('/') && !id.starts_with('.'))
        .map(|id| {
            let mut dir = user.join("themes").join(id);
            if !dir.is_dir() {
                dir = installed.join(id)
            }
            let label = id
                .split('-')
                .map(|word| {
                    let mut chars = word.chars();
                    chars
                        .next()
                        .map(|c| c.to_uppercase().to_string() + chars.as_str())
                        .unwrap_or_default()
                })
                .collect::<Vec<_>>()
                .join(" ");
            json!({"value":id,"label":label,"colors":swatches(&dir)})
        })
        .collect()
}

pub fn print_catalog(appearance: bool) -> Result<ExitCode> {
    let home = env::home_dir().context("Missing home directory")?;
    let user = home.join(".config/omarchy");
    let current = home.join(".local/state/omarchy/current");
    let theme = fs::read_to_string(current.join("theme.name")).unwrap_or_default();
    let theme = theme.trim();
    let wallpaper = current.join("background").canonicalize().ok();
    let mut walls = files(
        &current.join("theme/backgrounds"),
        Gallery::Wallpapers,
        true,
    );
    if !theme.is_empty() && !theme.contains('/') && !theme.starts_with('.') {
        walls.extend(files(
            &user.join("backgrounds").join(theme),
            Gallery::Wallpapers,
            true,
        ));
    }
    walls.sort_by(|a, b| a.value.cmp(&b.value));
    let index = wallpaper.as_ref().and_then(|target| {
        walls
            .iter()
            .position(|entry| entry.value.canonicalize().as_ref().ok() == Some(target))
    });
    let mut catalog = json!({"theme":theme,"wallpapers":walls,"wallpaper":index});
    if !appearance {
        catalog["themes"] = json!(themes(&user));
        catalog["screenshots"] = json!(captures(
            &["OMASNAP_SCREENSHOT_DIR", "OMARCHY_SCREENSHOT_DIR"],
            "XDG_PICTURES_DIR",
            "Pictures",
            Gallery::Screenshots,
        ));
        catalog["videos"] = json!(captures(
            &["OMARCHY_SCREENRECORD_DIR"],
            "XDG_VIDEOS_DIR",
            "Videos",
            Gallery::Videos,
        ));
    }
    println!("{catalog}");
    Ok(ExitCode::SUCCESS)
}

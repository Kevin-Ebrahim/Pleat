use crate::Files;
use std::{
    fmt::Write,
    fs,
    os::unix::{ffi::OsStrExt, fs::MetadataExt},
    path::{Path, PathBuf},
};

pub fn file_url(path: &Path) -> String {
    let mut url = String::from("file://");
    for &b in path.as_os_str().as_bytes() {
        if b.is_ascii_alphanumeric() || b"/-_.~".contains(&b) {
            url.push(b as char);
        } else {
            write!(url, "%{b:02X}").unwrap();
        }
    }
    url
}

// File watches follow symlinks. Watch the parent of each link as well so
// swapping a link (including a directory link) invalidates the asset.
pub(crate) fn watch_asset(path: &Path, files: &mut Files) {
    files.insert(path.to_owned());
    let mut current = PathBuf::new();
    let mut pending = path
        .components()
        .rev()
        .map(|c| PathBuf::from(c.as_os_str()))
        .collect::<Vec<_>>();
    let mut links = 0;
    while let Some(part) = pending.pop() {
        if part == Path::new("..") {
            current.pop();
            continue;
        }
        let candidate = current.join(&part);
        if let Ok(target) = candidate.read_link() {
            files.insert(current.clone());
            links += 1;
            if links > 40 {
                return;
            }
            pending.extend(
                target
                    .components()
                    .rev()
                    .map(|c| PathBuf::from(c.as_os_str())),
            );
        } else {
            current = candidate;
        }
    }
    if links > 0 {
        files.insert(current);
    }
}

fn modified(m: &fs::Metadata) -> i128 {
    m.mtime() as i128 * 1_000_000_000 + m.mtime_nsec() as i128
}

pub fn versioned_url(path: &Path, files: &mut Files) -> Option<String> {
    versioned_url_at(path, path, files)
}

pub(crate) fn versioned_url_at(path: &Path, disk: &Path, files: &mut Files) -> Option<String> {
    watch_asset(path, files);
    Some(format!("{}?v={}", file_url(path), asset_version(disk)?))
}

pub fn asset_version(disk: &Path) -> Option<String> {
    let m = disk.metadata().ok().filter(|m| m.is_file())?;
    let changed = m.ctime() as i128 * 1_000_000_000 + m.ctime_nsec() as i128;
    Some(format!(
        "{}-{}-{}-{changed}",
        m.dev(),
        m.ino(),
        modified(&m)
    ))
}

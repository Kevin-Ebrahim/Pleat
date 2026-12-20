use anyhow::{Context, Result, ensure};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs,
    io::Read,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
};

pub const RECEIPT: &str = ".pleat-install.json";

// Inventory and receipt reads must not follow a replaced symlink or wait
// for a writer if a file changes into a pipe between inspection and open.
pub(super) fn open_member(path: &Path) -> Result<fs::File> {
    use rustix::fs::{Mode, OFlags, open};
    let flags = OFlags::RDONLY | OFlags::CLOEXEC | OFlags::NONBLOCK | OFlags::NOFOLLOW;
    let file = fs::File::from(open(path, flags, Mode::empty())?);
    ensure!(
        file.metadata()?.is_file(),
        "unexpected file at {}",
        path.display()
    );
    Ok(file)
}

pub fn copy(source: &Path, destination: &Path) -> Result<()> {
    ensure!(
        source.join("widget.yaml").is_file(),
        "expected widget.yaml in the package root"
    );
    ensure!(
        !destination.starts_with(source),
        "cannot install a widget inside its source folder"
    );
    copy_dir(source, destination, source)
}

fn copy_dir(source: &Path, destination: &Path, root: &Path) -> Result<()> {
    fs::create_dir(destination)?;
    for entry in fs::read_dir(source)? {
        let entry = entry?;
        let name = entry.file_name();
        if source == root && name == ".git" {
            continue;
        }
        ensure!(
            name != RECEIPT,
            "package includes a reserved {RECEIPT} file"
        );
        let kind = entry.file_type()?;
        let path = entry.path();
        let out = destination.join(name);
        if kind.is_dir() {
            copy_dir(&path, &out, root)?;
        } else {
            ensure!(
                kind.is_file(),
                "expected a regular file at {}",
                path.strip_prefix(root)?.display()
            );
            let relative = path.strip_prefix(root)?;
            fs::copy(&path, &out)
                .with_context(|| format!("could not copy {}", relative.display()))?;
            let mode = entry.metadata()?.permissions().mode() & 0o777;
            fs::set_permissions(out, fs::Permissions::from_mode(mode))?;
        }
    }
    Ok(())
}

#[derive(PartialEq)]
pub enum Entry {
    Directory { mode: u32 },
    File { mode: u32, digest: [u8; 32] },
}

impl Entry {
    pub fn mode(&self) -> u32 {
        match self {
            Self::Directory { mode } | Self::File { mode, .. } => *mode,
        }
    }
}

pub type Inventory = BTreeMap<PathBuf, Entry>;

pub struct Change {
    pub path: PathBuf,
    pub before: Option<Entry>,
    pub after: Option<Entry>,
}

pub fn changes(mut before: Inventory, after: Inventory) -> Vec<Change> {
    let mut result = Vec::new();
    for (path, entry) in after {
        let previous = before.remove(&path);
        if previous.as_ref() != Some(&entry) {
            result.push(Change {
                path,
                before: previous,
                after: Some(entry),
            });
        }
    }
    result.extend(before.into_iter().map(|(path, entry)| Change {
        path,
        before: Some(entry),
        after: None,
    }));
    result
}

// The receipt format includes the root, empty directories and permissions.
// Only planning needs individual hashes. All checks use the same traversal.
pub fn digest(root: &Path) -> Result<String> {
    scan(root, None)
}

pub fn inspect(root: &Path) -> Result<(String, Inventory)> {
    let mut entries = Inventory::new();
    let digest = scan(root, Some(&mut entries))?;
    Ok((digest, entries))
}

fn scan(root: &Path, entries: Option<&mut Inventory>) -> Result<String> {
    let mut hash = Sha256::new();
    visit(root, root, &mut hash, &mut [0; 16384], entries)?;
    use std::fmt::Write;
    let mut value = String::with_capacity(64);
    for byte in hash.finalize() {
        write!(value, "{byte:02x}").unwrap();
    }
    Ok(value)
}

fn visit(
    root: &Path,
    path: &Path,
    hash: &mut Sha256,
    buffer: &mut [u8],
    mut entries: Option<&mut Inventory>,
) -> Result<()> {
    let meta = path.symlink_metadata()?;
    let relative = path.strip_prefix(root)?;
    let name = relative.as_os_str().as_encoded_bytes();
    let mode = meta.permissions().mode();
    hash.update((name.len() as u64).to_le_bytes());
    hash.update(name);
    hash.update(mode.to_le_bytes());
    if meta.is_dir() {
        if let Some(map) = &mut entries {
            map.insert(relative.to_owned(), Entry::Directory { mode });
        }
        let mut children = fs::read_dir(path)?.collect::<std::io::Result<Vec<_>>>()?;
        children.sort_by_key(|entry| entry.file_name());
        for entry in children {
            if path != root || entry.file_name() != RECEIPT {
                visit(root, &entry.path(), hash, buffer, entries.as_deref_mut())?;
            }
        }
    } else {
        ensure!(meta.is_file(), "unexpected file at {}", path.display());
        hash.update(meta.len().to_le_bytes());
        let mut file = open_member(path)?;
        let mut content = Sha256::new();
        loop {
            let n = file.read(buffer)?;
            if n == 0 {
                break;
            }
            hash.update(&buffer[..n]);
            if entries.is_some() {
                content.update(&buffer[..n]);
            }
        }
        if let Some(entries) = entries {
            entries.insert(
                relative.to_owned(),
                Entry::File {
                    mode,
                    digest: content.finalize().into(),
                },
            );
        }
    }
    Ok(())
}

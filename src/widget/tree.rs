use anyhow::{Context, Result, ensure};
use sha2::{Digest, Sha256};
use std::{fs, io::Read, os::unix::fs::PermissionsExt, path::Path};

pub const RECEIPT: &str = ".pleat-install.json";

pub fn copy(source: &Path, destination: &Path) -> Result<()> {
    ensure!(
        source.join("widget.yaml").is_file(),
        "expected widget.yaml in {}",
        source.display()
    );
    ensure!(
        !destination.starts_with(source),
        "cannot install a widget inside its source folder"
    );
    copy_dir(source, destination, true)
}

fn copy_dir(source: &Path, destination: &Path, root: bool) -> Result<()> {
    fs::create_dir(destination)?;
    for entry in fs::read_dir(source)? {
        let entry = entry?;
        let name = entry.file_name();
        if root && name == ".git" {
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
            copy_dir(&path, &out, false)?;
        } else {
            ensure!(
                kind.is_file(),
                "expected a regular file at {}",
                path.display()
            );
            fs::copy(&path, &out).with_context(|| format!("could not copy {}", path.display()))?;
            let mode = entry.metadata()?.permissions().mode() & 0o777;
            fs::set_permissions(out, fs::Permissions::from_mode(mode))?;
        }
    }
    Ok(())
}

// Include names, file types, permissions and empty directories. Never follow a
// symlink introduced after installation, even when checking for local edits.
pub fn digest(root: &Path) -> Result<String> {
    let mut hash = Sha256::new();
    let mut buffer = [0; 16384];
    visit(root, root, &mut hash, &mut buffer)?;
    use std::fmt::Write;
    let mut value = String::with_capacity(64);
    for byte in hash.finalize() {
        write!(value, "{byte:02x}").unwrap();
    }
    Ok(value)
}

fn visit(root: &Path, path: &Path, hash: &mut Sha256, buffer: &mut [u8]) -> Result<()> {
    let meta = path.symlink_metadata()?;
    let name = path.strip_prefix(root)?.as_os_str().as_encoded_bytes();
    hash.update((name.len() as u64).to_le_bytes());
    hash.update(name);
    hash.update(meta.permissions().mode().to_le_bytes());
    if meta.is_dir() {
        let mut entries = fs::read_dir(path)?.collect::<std::io::Result<Vec<_>>>()?;
        entries.sort_by_key(|entry| entry.file_name());
        for entry in entries {
            if path != root || entry.file_name() != RECEIPT {
                visit(root, &entry.path(), hash, buffer)?;
            }
        }
    } else {
        ensure!(meta.is_file(), "unexpected file at {}", path.display());
        hash.update(meta.len().to_le_bytes());
        let mut file = fs::File::open(path)?;
        loop {
            let n = file.read(buffer)?;
            if n == 0 {
                break;
            }
            hash.update(&buffer[..n]);
        }
    }
    Ok(())
}

#[derive(PartialEq)]
pub struct File {
    mode: u32,
    digest: Vec<u8>,
}

impl File {
    pub fn executable(&self) -> bool {
        self.mode & 0o111 != 0
    }
}

pub fn inventory(root: &Path) -> Result<std::collections::BTreeMap<std::path::PathBuf, File>> {
    let mut files = std::collections::BTreeMap::new();
    let mut dirs = vec![root.to_owned()];
    while let Some(dir) = dirs.pop() {
        for item in fs::read_dir(dir)? {
            let item = item?;
            let path = item.path();
            if item.file_type()?.is_dir() {
                dirs.push(path);
                continue;
            }
            if item.file_name() == RECEIPT {
                continue;
            }
            ensure!(
                item.file_type()?.is_file(),
                "unexpected file at {}",
                path.display()
            );
            let mut hash = Sha256::new();
            let mut source = fs::File::open(&path)?;
            let mut buf = [0; 16384];
            loop {
                let n = source.read(&mut buf)?;
                if n == 0 {
                    break;
                }
                hash.update(&buf[..n]);
            }
            files.insert(
                path.strip_prefix(root)?.to_owned(),
                File {
                    mode: item.metadata()?.permissions().mode(),
                    digest: hash.finalize().to_vec(),
                },
            );
        }
    }
    Ok(files)
}

//! Reuse summaries only within a login. Persist only display aggregates, never rollout paths,
//! turn IDs, message contents or the parser state needed to continue a turn.
use super::{Sessions, Summary};
use jiff::{Timestamp, tz::TimeZone};
use std::{
    collections::HashMap,
    fs, io,
    io::Write,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
};

const MAX_BYTES: usize = 4 * 1024 * 1024;

pub(super) struct Cache {
    path: PathBuf,
    scope: String,
    previous: HashMap<String, Summary>,
    current: HashMap<String, PathBuf>,
}

impl Cache {
    pub(super) fn open(dir: &Path, now: Timestamp, zone: &TimeZone) -> Option<Self> {
        let info = dir.symlink_metadata().ok()?;
        if !dir.is_absolute()
            || !info.is_dir()
            || info.mode() & 0o077 != 0
            || info.uid() != rustix::process::geteuid().as_raw()
        {
            return None;
        }
        let path = dir.join("pleat-ai-usage-v1.json");
        let scope = format!(
            "{}:{}",
            zone.iana_name()?,
            now.to_zoned(zone.clone()).date()
        );
        let previous = path
            .symlink_metadata()
            .ok()
            .filter(|m| m.is_file() && m.len() <= MAX_BYTES as u64)
            .and_then(|_| fs::read(&path).ok())
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        Some(Self {
            path,
            scope,
            previous,
            current: HashMap::new(),
        })
    }

    fn key(&self, m: &fs::Metadata) -> String {
        format!(
            "{}:{}:{}:{}:{}:{}:{}:{}",
            self.scope,
            m.dev(),
            m.ino(),
            m.len(),
            m.mtime(),
            m.mtime_nsec(),
            m.ctime(),
            m.ctime_nsec()
        )
    }

    pub(super) fn restore(&mut self, path: &Path, m: &fs::Metadata) -> Option<Summary> {
        let key = self.key(m);
        let summary = self.previous.remove(&key)?;
        // A matching timestamp alone doesn't establish that this log is readable.
        let file = fs::File::open(path).ok()?;
        (self.key(&file.metadata().ok()?) == key).then_some(summary)
    }

    pub(super) fn remember(&mut self, m: &fs::Metadata, path: &Path) {
        self.current.insert(self.key(m), path.to_owned());
    }

    pub(super) fn save(self, sessions: &Sessions) -> io::Result<()> {
        let current: HashMap<_, _> = self
            .current
            .into_iter()
            .map(|(key, path)| (key, &sessions[&path].summary))
            .collect();
        // Bound serialization as well as the file, even if a model name is huge.
        let mut bytes = vec![0; MAX_BYTES];
        let mut remaining = &mut bytes[..];
        serde_json::to_writer(&mut remaining, &current)?;
        let len = MAX_BYTES - remaining.len();
        let mut tmp = tempfile::NamedTempFile::new_in(self.path.parent().unwrap())?;
        tmp.write_all(&bytes[..len])?;
        tmp.persist(self.path)?;
        Ok(())
    }
}

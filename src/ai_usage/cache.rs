//! Reuse summaries only within a login. Persist only display aggregates, never rollout paths,
//! turn IDs, message contents or the parser state needed to continue a turn.
use super::{Revision, Sessions, Summary};
use jiff::{Timestamp, tz::TimeZone};
use serde_json::value::RawValue;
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
            .filter(|m| {
                m.is_file()
                    && m.mode() & 0o077 == 0
                    && m.uid() == info.uid()
                    && m.len() <= MAX_BYTES as u64
            })
            .and_then(|_| fs::read(&path).ok())
            .and_then(|bytes| {
                // A changed quota can still look valid. Check the original bytes before parsing.
                let (checksum, data): (&str, &RawValue) = serde_json::from_slice(&bytes).ok()?;
                if pleat::sha256_hex(data.get().as_bytes()) != checksum {
                    return None;
                }
                serde_json::from_str(data.get()).ok()
            })
            .unwrap_or_default();
        Some(Self {
            path,
            scope,
            previous,
        })
    }

    fn key(&self, revision: Revision) -> String {
        let Revision {
            identity: (dev, ino),
            len,
            modified: (mtime, mnsec),
            changed: (ctime, cnsec),
        } = revision;
        format!(
            "{}:{dev}:{ino}:{len}:{mtime}:{mnsec}:{ctime}:{cnsec}",
            self.scope
        )
    }

    pub(super) fn restore(&mut self, path: &Path, revision: Revision) -> Option<Summary> {
        let summary = self.previous.remove(&self.key(revision))?;
        if let Some((_, windows)) = &summary.limits
            && (!(1..=2).contains(&windows.len())
                || windows
                    .iter()
                    .any(|w| w.minutes == 0 || w.reset <= 0 || !(0.0..=100.0).contains(&w.left)))
        {
            return None;
        }
        for day in summary.days.values() {
            let tokens: u128 = day.models.values().map(|m| u128::from(m.tokens)).sum();
            if day.cached > day.input || tokens != u128::from(day.input) + u128::from(day.output) {
                return None;
            }
        }
        let file = fs::File::open(path).ok()?;
        (Revision::from(&file.metadata().ok()?) == revision).then_some(summary)
    }

    pub(super) fn save(self, sessions: &Sessions) -> io::Result<()> {
        let current: HashMap<_, _> = sessions
            .values()
            .filter(|s| s.offset != 0 && s.offset == s.revision.len)
            .map(|s| (self.key(s.revision), &s.summary))
            .collect();
        // Bound serialization as well as the file, even if a model name is huge.
        let mut bytes = vec![0; MAX_BYTES];
        let mut remaining = &mut bytes[..];
        serde_json::to_writer(&mut remaining, &current)?;
        let len = MAX_BYTES - remaining.len();
        let data = &bytes[..len];
        let checksum = pleat::sha256_hex(data);
        let mut tmp = tempfile::NamedTempFile::new_in(self.path.parent().unwrap())?;
        write!(tmp, r#"["{checksum}","#)?;
        tmp.write_all(data)?;
        tmp.write_all(b"]")?;
        if tmp.as_file().metadata()?.len() > MAX_BYTES as u64 {
            return Ok(());
        }
        tmp.persist(self.path)?;
        Ok(())
    }
}

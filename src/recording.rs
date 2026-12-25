use anyhow::{Context, Result, ensure};
use rustix::{
    event::{PollFd, PollFlags, poll},
    fd::OwnedFd,
    fs::inotify::{self, CreateFlags, ReadFlags, WatchFlags},
};
use serde::Serialize;
use std::{
    env, fs,
    io::{self, Write},
    mem::MaybeUninit,
    os::unix::{fs::MetadataExt, process::CommandExt},
    path::{Path, PathBuf},
    process::Command,
    thread,
    time::{Duration, Instant, UNIX_EPOCH},
};

#[derive(Serialize)]
struct Recording {
    session: String,
    seconds: u64,
    size: Option<String>,
}

// Omarchy publishes this file only once the recorder has created the video.
// Its timestamp excludes time in the picker and survives a Pleat restart.
fn current(marker: &Path) -> Option<Recording> {
    let meta = marker.metadata().ok()?;
    let started = meta.modified().ok()?;
    let pid: u32 = fs::read_to_string(marker).ok()?.trim().parse().ok()?;
    let process = PathBuf::from(format!("/proc/{pid}"));
    if process.metadata().ok()?.uid() != meta.uid() {
        return None;
    }
    let exe = process.join("exe").read_link().ok()?;
    let name = exe.file_name()?.to_str()?.trim_end_matches(" (deleted)");
    if !matches!(name, "gpu-screen-recorder" | "wf-recorder") {
        return None;
    }
    let args = fs::read(process.join("cmdline")).unwrap_or_default();
    Some(Recording {
        session: format!(
            "{pid}-{}",
            started.duration_since(UNIX_EPOCH).ok()?.as_nanos()
        ),
        seconds: started.elapsed().unwrap_or_default().as_secs(),
        size: dimensions(&args),
    })
}

fn dimensions(args: &[u8]) -> Option<String> {
    let mut args = args.split(|c| *c == 0);
    let mut region = None;
    while let Some(flag) = args.next() {
        if !matches!(flag, b"-s" | b"-w" | b"-g") {
            continue;
        }
        let value = std::str::from_utf8(args.next()?).ok()?;
        let value = match flag {
            b"-w" => match value.split_once('+') {
                Some((size, _)) => size,
                None => continue,
            },
            b"-g" => value.split_once(' ')?.1,
            _ => value,
        };
        let (w, h) = value.split_once('x')?;
        let (w, h) = (w.parse::<u32>().ok()?, h.parse::<u32>().ok()?);
        if w == 0 || h == 0 {
            continue;
        }
        let size = format!("{w} × {h}");
        if flag == b"-s" {
            return Some(size);
        }
        region = Some(size);
    }
    region
}

const MARKER: &str = "omarchy-screenrecord-pid";
const TICK: Duration = Duration::from_millis(500);

// Watch the directory before the first sample. Omarchy creates and deletes the
// marker, so a watch on the file would not survive a second recording.
fn watch(dir: &Path) -> io::Result<OwnedFd> {
    let fd = inotify::init(CreateFlags::NONBLOCK | CreateFlags::CLOEXEC)?;
    inotify::add_watch(
        &fd,
        dir,
        WatchFlags::CREATE
            | WatchFlags::ATTRIB
            | WatchFlags::CLOSE_WRITE
            | WatchFlags::DELETE
            | WatchFlags::MOVE
            | WatchFlags::MOVE_SELF,
    )?;
    Ok(fd)
}

fn marker_changed(fd: &OwnedFd) -> io::Result<bool> {
    let mut buf = [MaybeUninit::uninit(); 4096];
    let mut events = inotify::Reader::new(fd, &mut buf);
    let mut changed = false;
    loop {
        let event = events.next()?;
        if event
            .events()
            .intersects(ReadFlags::IGNORED | ReadFlags::MOVE_SELF)
        {
            return Err(io::Error::other("recording directory watch lost"));
        }
        changed |= event.events().contains(ReadFlags::QUEUE_OVERFLOW)
            || event
                .file_name()
                .is_some_and(|name| name.to_bytes() == MARKER.as_bytes());
        if events.is_buffer_empty() {
            return Ok(changed);
        }
    }
}

// Unrelated runtime files must neither trigger a sample nor postpone the next
// tick. A closed output pipe should end the feed even while the bar is idle.
fn wait(fd: &OwnedFd, timeout: Duration) -> io::Result<bool> {
    let stdout = io::stdout();
    let mut fds = [
        PollFd::new(fd, PollFlags::IN),
        PollFd::new(&stdout, PollFlags::empty()),
    ];
    let deadline = Instant::now() + timeout;
    while let Some(left) = deadline.checked_duration_since(Instant::now()) {
        if poll(&mut fds, Some(&left.try_into().unwrap()))? == 0 {
            break;
        }
        if !fds[1].revents().is_empty() {
            return Ok(false);
        }
        if marker_changed(fd)? {
            break;
        }
    }
    Ok(true)
}

pub fn run(stop: Option<&str>) -> Result<()> {
    let dir = PathBuf::from(env::var_os("XDG_RUNTIME_DIR").context("missing runtime directory")?);
    let marker = dir.join(MARKER);
    if let Some(session) = stop {
        ensure!(
            current(&marker).is_some_and(|r| r.session == session),
            "recording changed"
        );
        return Err(Command::new("omarchy-capture-screenrecording")
            .arg("--stop-recording")
            .exec()
            .into());
    }

    let mut watcher = watch(&dir).ok();
    loop {
        let sample = current(&marker);
        if let Err(error) = writeln!(io::stdout().lock(), "{}", serde_json::to_string(&sample)?) {
            if error.kind() == io::ErrorKind::BrokenPipe {
                return Ok(());
            }
            return Err(error.into());
        }
        if let Some(fd) = &watcher {
            // Keep checking a published PID even if it is incomplete or the recorder exits.
            let timeout = if sample.is_some() || marker.exists() {
                TICK
            } else {
                Duration::from_secs(30)
            };
            match wait(fd, timeout) {
                Ok(true) => continue,
                Ok(false) => return Ok(()),
                Err(_) => watcher = None,
            }
        }
        // Preserve polling on systems where a watch cannot be used.
        thread::sleep(TICK);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn watch_follows_marker_creation_replacement_and_removal() {
        let dir = tempfile::tempdir().unwrap();
        let marker = dir.path().join(MARKER);
        let other = dir.path().join("unrelated");
        let fd = watch(dir.path()).unwrap();
        fs::write(&other, "1").unwrap();
        assert!(!marker_changed(&fd).unwrap());
        fs::write(&marker, "2").unwrap();
        assert!(marker_changed(&fd).unwrap());
        fs::rename(other, &marker).unwrap();
        assert!(marker_changed(&fd).unwrap());
        fs::remove_file(marker).unwrap();
        assert!(marker_changed(&fd).unwrap());
    }

    #[test]
    fn uses_output_size_before_capture_geometry() {
        assert_eq!(
            dimensions(b"rec\0-w\x001920x1080+0+0\0-s\x001280x720\0").as_deref(),
            Some("1280 × 720")
        );
        assert_eq!(
            dimensions(b"rec\0-g\0-5,10 800x600\0").as_deref(),
            Some("800 × 600")
        );
        assert_eq!(
            dimensions(b"rec\0-w\0portal\0-s\x001920x1080\0").as_deref(),
            Some("1920 × 1080")
        );
        assert_eq!(dimensions(b"rec\0-w\0DP-1\0-s\x000x0\0"), None);
        assert_eq!(dimensions(b"rec\0-o\0HDMI-A-1\0"), None);
    }
}

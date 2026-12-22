use anyhow::{Context, Result, ensure};
use serde::Serialize;
use std::{
    env, fs,
    io::{self, Write},
    os::unix::{fs::MetadataExt, process::CommandExt},
    path::{Path, PathBuf},
    process::Command,
    thread,
    time::{Duration, UNIX_EPOCH},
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

pub fn run(stop: Option<&str>) -> Result<()> {
    let marker =
        PathBuf::from(env::var_os("XDG_RUNTIME_DIR").context("missing runtime directory")?)
            .join("omarchy-screenrecord-pid");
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

    loop {
        let sample = current(&marker);
        if let Err(error) = writeln!(io::stdout().lock(), "{}", serde_json::to_string(&sample)?) {
            if error.kind() == io::ErrorKind::BrokenPipe {
                return Ok(());
            }
            return Err(error.into());
        }
        thread::sleep(Duration::from_millis(500));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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

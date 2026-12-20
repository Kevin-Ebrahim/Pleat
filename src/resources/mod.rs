//! One long-lived sampler per shell. Process accounting runs only on the Apps page.
mod apps;
mod gpu;

use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    io::{self, Write},
    path::Path,
    thread,
    time::{Duration, Instant},
};

fn number(path: impl AsRef<Path>) -> Option<u64> {
    fs::read_to_string(path).ok()?.trim().parse().ok()
}

fn fields(text: &str) -> HashMap<&str, u64> {
    text.lines()
        .filter_map(|line| {
            let (name, value) = line.split_once(':')?;
            Some((name, value.split_whitespace().next()?.parse().ok()?))
        })
        .collect()
}

fn memory(text: &str) -> Value {
    let mem = fields(text);
    let get = |key: &str| mem.get(key).copied().unwrap_or(0);
    let total = get("MemTotal");
    if total == 0 || !mem.contains_key("MemAvailable") {
        return Value::Null;
    }
    let available = get("MemAvailable").min(total);
    let free = get("MemFree").min(available);
    let used = total - available;
    json!({"percent": (100 * used + total/2)/total, "total":total, "used":used,
        "available":available, "free":free, "reclaimable":available-free,
        "swapTotal":get("SwapTotal"), "swap":get("SwapTotal").saturating_sub(get("SwapFree"))})
}

#[derive(Clone, Copy)]
struct Ticks {
    total: u64,
    idle: u64,
}

impl Ticks {
    fn parse(line: &str) -> Option<Self> {
        // Guest time is already included in user/nice. Waiting for I/O isn't CPU work.
        let ticks: Vec<u64> = line
            .split_whitespace()
            .skip(1)
            .take(8)
            .map(str::parse)
            .collect::<Result<_, _>>()
            .ok()?;
        Some(Self {
            total: ticks.iter().sum(),
            idle: ticks.get(3)? + ticks.get(4)?,
        })
    }

    fn usage(self, previous: Self) -> Option<u64> {
        let total = self.total.checked_sub(previous.total)?;
        let idle = self.idle.saturating_sub(previous.idle);
        (total > 0).then(|| (100 * total.saturating_sub(idle) + total / 2) / total)
    }
}

#[derive(Default)]
struct Cpu {
    previous: HashMap<String, Ticks>,
    name: String,
    sensor: Option<std::path::PathBuf>,
    energy: Option<(Instant, u64)>,
}

impl Cpu {
    fn new() -> Self {
        let info = fs::read_to_string("/proc/cpuinfo").unwrap_or_default();
        let name = info
            .lines()
            .filter_map(|l| l.split_once(':'))
            .find(|(k, _)| k.trim() == "model name")
            .map(|(_, v)| v.trim())
            .unwrap_or("Processor");
        let sensor = fs::read_dir("/sys/class/hwmon")
            .into_iter()
            .flatten()
            .flatten()
            .map(|entry| entry.path())
            .find(|p| {
                matches!(
                    fs::read_to_string(p.join("name"))
                        .unwrap_or_default()
                        .trim(),
                    "coretemp" | "k10temp" | "zenpower" | "cpu_thermal"
                )
            })
            .map(|p| p.join("temp1_input"));
        Self {
            name: name.into(),
            sensor,
            ..Self::default()
        }
    }

    fn package_watts(&mut self) -> Option<f64> {
        let energy = number("/sys/class/powercap/intel-rapl:0/energy_uj")?;
        let now = Instant::now();
        let (then, before) = self.energy.replace((now, energy))?;
        let micros = now.duration_since(then).as_micros();
        if micros == 0 {
            return None;
        }
        Some(energy.checked_sub(before)? as f64 / micros as f64)
    }

    fn sample(&mut self, stat: &str) -> Value {
        let mut current = HashMap::new();
        let mut cores = Vec::new();
        let mut percent = None;
        for line in stat.lines().take_while(|line| line.starts_with("cpu")) {
            let Some(ticks) = Ticks::parse(line) else {
                continue;
            };
            let name = line.split_whitespace().next().unwrap();
            let load = self.previous.get(name).and_then(|old| ticks.usage(*old));
            if name == "cpu" {
                percent = load
            } else {
                cores.push(load)
            }
            current.insert(name.to_string(), ticks);
        }
        self.previous = current;
        let temperature = self.sensor.as_ref().and_then(number).map(|t| t / 1000);
        let mhz = number("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq").map(|f| f / 1000);
        json!({"percent":percent, "model":self.name,"cores":cores,"temperature":temperature,
            "mhz":mhz, "watts":self.package_watts()})
    }
}

pub fn stream(metric: Option<&str>, with_gpu: bool) -> io::Result<()> {
    let mut cpu = Cpu::new();
    let mut gpu = with_gpu.then(gpu::Gpu::detect);
    let mut apps = apps::Processes::default();
    // CPU and GPU rankings need two readings. Shorten only the first
    // interval so opening Apps doesn't cost a full refresh cycle.
    let mut interval = match metric {
        Some("cpu" | "gpu") => Duration::from_millis(200),
        _ => Duration::from_secs(1),
    };
    loop {
        let start = Instant::now();
        let stat = fs::read_to_string("/proc/stat").unwrap_or_default();
        let sample = if let Some(metric) = metric {
            apps.sample(metric, &stat, start)
        } else {
            let ram = memory(&fs::read_to_string("/proc/meminfo").unwrap_or_default());
            json!({"cpu":cpu.sample(&stat), "ram":ram, "gpu":gpu.as_mut().map(|g|g.sample(start))})
        };
        if let Err(e) = writeln!(io::stdout().lock(), "{sample}") {
            return if e.kind() == io::ErrorKind::BrokenPipe {
                Ok(())
            } else {
                Err(e)
            };
        }
        thread::sleep(interval.saturating_sub(start.elapsed()));
        interval = Duration::from_secs(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn usage_excludes_io_wait_guest_and_reset_counters() {
        let mut cpu = Cpu::default();
        let before = "cpu 10 0 4 60 2 0 0 0 4\ncpu0 10 0 4 60 2 0 0 0 4";
        assert!(cpu.sample(before)["percent"].is_null());
        let after = "cpu 13 0 5 64 4 0 0 0 5\ncpu0 13 0 5 64 4 0 0 0 5\ncpu1 0 0 0 0 0";
        let data = cpu.sample(after);
        assert_eq!(data["percent"], 40);
        assert_eq!(data["cores"], json!([40, null]));
        assert!(cpu.sample(before)["percent"].is_null());
    }

    #[test]
    fn memory_uses_available_and_keeps_swap_separate() {
        let data = memory(
            "MemTotal: 1000 kB\nMemAvailable: 400 kB\nMemFree: 100 kB\nSwapTotal: 500 kB\nSwapFree: 50 kB",
        );
        assert_eq!(data["percent"], 60);
        assert_eq!(data["reclaimable"], 300);
        assert_eq!(data["swap"], 450);
        assert!(memory("MemTotal: 50").is_null());
    }
}

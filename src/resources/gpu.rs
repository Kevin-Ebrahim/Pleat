use super::number;
use serde_json::{Value, json};
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
    time::Instant,
};

#[derive(Default)]
pub(super) struct Gpu {
    card: PathBuf,
    driver: String,
    pub(super) pci: String,
    idle: Option<(Instant, u64)>,
}

impl Gpu {
    pub fn detect() -> Self {
        let mut cards = fs::read_dir("/sys/class/drm")
            .into_iter()
            .flatten()
            .flatten()
            .filter(|e| {
                e.file_name().to_str().is_some_and(|s| {
                    s.strip_prefix("card")
                        .is_some_and(|n| n.parse::<u32>().is_ok())
                })
            })
            .map(|e| e.path())
            .collect::<Vec<_>>();
        cards.sort_by_key(|p| (number(p.join("device/boot_vga")) != Some(1), p.clone()));
        for card in cards {
            let data = fs::read_to_string(card.join("device/uevent")).unwrap_or_default();
            let field = |key: &str| {
                data.lines()
                    .find_map(|l| l.strip_prefix(key))
                    .unwrap_or("")
                    .to_owned()
            };
            let driver = field("DRIVER=");
            if matches!(driver.as_str(), "amdgpu" | "i915" | "xe" | "nvidia")
                || card.join("device/gpu_busy_percent").exists()
            {
                return Self {
                    card,
                    driver,
                    pci: field("PCI_SLOT_NAME="),
                    idle: None,
                };
            }
        }
        Self::default()
    }

    fn awake(&mut self, now: Instant, idle: u64) -> Option<u64> {
        let (previous, before) = self.idle.replace((now, idle))?;
        let elapsed = now.duration_since(previous).as_millis() as u64;
        let slept = idle.checked_sub(before)?;
        (elapsed > 0).then(|| (elapsed.saturating_sub(slept) * 100 + elapsed / 2) / elapsed)
    }

    pub fn sample(&mut self, now: Instant) -> Value {
        if self.card.as_os_str().is_empty() {
            return Value::Null;
        }
        let device = self.card.join("device");
        let mut data = json!({"model":format!("{} · {}",self.driver,self.pci),"percent":null});
        if fs::read_to_string(device.join("power/runtime_status"))
            .is_ok_and(|s| s.trim() == "suspended")
        {
            self.idle = None;
            data["suspended"] = json!(true);
            data["percent"] = json!(0);
            return data;
        }
        if self.driver == "nvidia" {
            return nvidia(&self.pci).unwrap_or(data);
        }
        let mut percent = number(device.join("gpu_busy_percent")).filter(|n| *n <= 100);
        if self.driver == "i915" && percent.is_none() {
            let gt = self.card.join("gt/gt0");
            if number(gt.join("rc6_enable")).is_some_and(|v| v > 0)
                && let Some(idle) = number(gt.join("rc6_residency_ms"))
            {
                // RC6 residency measures sleep, not engine utilisation.
                percent = self.awake(now, idle);
                data["estimated"] = json!(true);
            } else {
                self.idle = None
            }
            data["mhz"] = json!(number(self.card.join("gt_act_freq_mhz")));
        }
        data["percent"] = json!(percent);
        data["vram"] = json!(mib(&device, "mem_info_vram_used"));
        data["capacity"] = json!(mib(&device, "mem_info_vram_total"));
        if let Some(hw) = fs::read_dir(device.join("hwmon"))
            .into_iter()
            .flatten()
            .flatten()
            .next()
        {
            let sensor = |name: &str| number(hw.path().join(name));
            data["temperature"] = json!(sensor("temp1_input").map(|v| v / 1000));
            data["watts"] = json!(sensor("power1_average").map(|v| v / 1_000_000));
            data["fan"] = json!(sensor("fan1_input"));
            data["mhz"] = json!(sensor("freq1_input").map(|v| v / 1_000_000));
        }
        data
    }
}

fn mib(path: &Path, key: &str) -> Option<u64> {
    number(path.join(key)).map(|v| v / 1_048_576)
}

fn nvidia(pci: &str) -> Option<Value> {
    let query = concat!(
        "--query-gpu=name,utilization.gpu,memory.used,memory.total,",
        "temperature.gpu,power.draw,clocks.current.graphics"
    );
    let output = Command::new("timeout")
        .args([
            "-k",
            "1",
            "1",
            "nvidia-smi",
            "-i",
            pci,
            query,
            "--format=csv,noheader,nounits",
        ])
        .output()
        .ok()?;
    if !output.status.success() {
        return None;
    }
    nvidia_sample(&String::from_utf8_lossy(&output.stdout))
}

fn nvidia_sample(text: &str) -> Option<Value> {
    let (name, fields) = text.trim().split_once(',')?;
    let mut data = json!({"model":name});
    for (key, field) in ["percent", "vram", "capacity", "temperature", "watts", "mhz"]
        .iter()
        .zip(fields.split(','))
    {
        data[*key] = json!(field.trim().parse::<f64>().ok().map(f64::round));
    }
    Some(data)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;
    #[test]
    fn estimate_requires_two_monotonic_samples() {
        let mut gpu = Gpu::default();
        let t = Instant::now();
        assert_eq!(gpu.awake(t, 500), None);
        assert_eq!(gpu.awake(t + Duration::from_secs(2), 2000), Some(25));
        assert_eq!(gpu.awake(t + Duration::from_secs(3), 50), None);
    }

    #[test]
    fn reads_amd_memory_and_skips_suspended_devices() {
        let card = tempfile::tempdir().unwrap();
        let device = card.path().join("device");
        fs::create_dir_all(device.join("power")).unwrap();
        fs::write(device.join("gpu_busy_percent"), "36\n").unwrap();
        fs::write(device.join("mem_info_vram_used"), "2097152").unwrap();
        let mut gpu = Gpu {
            card: card.path().to_owned(),
            driver: "amdgpu".into(),
            ..Gpu::default()
        };
        let sample = gpu.sample(Instant::now());
        assert_eq!(sample["percent"], 36);
        assert_eq!(sample["vram"], 2);
        fs::write(device.join("power/runtime_status"), "suspended\n").unwrap();
        assert_eq!(gpu.sample(Instant::now())["percent"], 0);
    }

    #[test]
    fn unsupported_sensors_do_not_discard_nvidia_usage() {
        let data = nvidia_sample("GeForce, 23, 2100, 4096, 64, [N/A], 1450\n").unwrap();
        assert_eq!(data["percent"], 23.0);
        assert!(data["watts"].is_null());
        assert_eq!(data["mhz"], 1450.0);
    }
}

use super::{Ticks, fields, gpu::Gpu};
use serde_json::{Value, json};
use std::{collections::HashMap, fs, path::Path, time::Instant};

#[derive(Default)]
pub(super) struct Processes {
    previous: HashMap<String, u64>,
    last: Option<(Instant, u64)>,
    gpu: Option<Gpu>,
}

fn process(line: &str) -> Option<(&str, u64, &str)> {
    // comm can contain spaces and parentheses. The remaining fields start at state (3).
    let (prefix, tail) = line.rsplit_once(") ")?;
    let name = prefix.split_once('(')?.1;
    let mut columns = tail.split_whitespace();
    let user = columns.nth(11)?.parse::<u64>().ok()?;
    let system = columns.next()?.parse::<u64>().ok()?;
    let start = columns.nth(6)?;
    Some((name, user + system, start))
}

fn engines(text: &str, pci: &str, readings: &mut HashMap<String, u64>) {
    let field = |key: &str| {
        text.lines()
            .find_map(|l| l.strip_prefix(key))
            .map(str::trim)
    };
    let Some(client) = field("drm-client-id:") else {
        return;
    };
    if field("drm-pdev:") != Some(pci) {
        return;
    }
    for line in text.lines() {
        if let Some((engine, time)) = line
            .strip_prefix("drm-engine-")
            .and_then(|s| s.split_once(':'))
            && let Some(ns) = time.trim().strip_suffix(" ns").and_then(|s| s.parse().ok())
        {
            readings.insert(format!("{client}:{engine}"), ns);
        }
    }
}

fn gpu_times(path: &Path, pci: &str) -> HashMap<String, u64> {
    let mut clients = HashMap::new();
    for fd in fs::read_dir(path.join("fd"))
        .into_iter()
        .flatten()
        .flatten()
    {
        if fs::read_link(fd.path()).is_ok_and(|p| p.starts_with("/dev/dri"))
            && let Ok(text) = fs::read_to_string(path.join("fdinfo").join(fd.file_name()))
        {
            engines(&text, pci, &mut clients);
        }
    }
    clients
}

impl Processes {
    pub fn sample(&mut self, metric: &str, stat: &str, now: Instant) -> Value {
        if metric == "gpu" && self.gpu.get_or_insert_with(Gpu::detect).pci.is_empty() {
            return json!([]);
        }
        let total = stat
            .lines()
            .next()
            .and_then(Ticks::parse)
            .map_or(0, |t| t.total);
        let previous = self.last.replace((now, total));
        let divisor = match metric {
            "cpu" => previous.map(|(_, n)| total.saturating_sub(n) as f64),
            "gpu" => previous.map(|(t, _)| now.duration_since(t).as_nanos() as f64),
            _ => Some(1.0),
        };
        let mut counters = HashMap::new();
        let mut totals = HashMap::<String, u64>::new();
        for entry in fs::read_dir("/proc").into_iter().flatten().flatten() {
            let Ok(pid) = entry.file_name().to_string_lossy().parse::<u32>() else {
                continue;
            };
            let path = entry.path();
            let Ok(line) = fs::read_to_string(path.join("stat")) else {
                continue;
            };
            let Some((name, ticks, start)) = process(&line) else {
                continue;
            };
            let amount = match metric {
                "ram" => fs::read_to_string(path.join("status"))
                    .ok()
                    .and_then(|s| fields(&s).get("VmRSS").copied())
                    .unwrap_or(0),
                "gpu" => {
                    let gpu = self.gpu.get_or_insert_with(Gpu::detect);
                    let mut busiest = 0;
                    for (key, ns) in gpu_times(&path, &gpu.pci) {
                        if let Some(&old) = self.previous.get(&key)
                            && !counters.contains_key(&key)
                        {
                            busiest = busiest.max(ns.saturating_sub(old));
                        }
                        counters.insert(key, ns);
                    }
                    busiest
                }
                _ => {
                    let key = format!("{pid}:{start}");
                    let delta = ticks.saturating_sub(*self.previous.get(&key).unwrap_or(&ticks));
                    counters.insert(key, ticks);
                    delta
                }
            };
            if amount > 0 {
                *totals.entry(name.to_owned()).or_default() += amount;
            }
        }
        self.previous = counters;
        let Some(denominator) = divisor.filter(|v| *v > 0.0) else {
            return Value::Null;
        };
        let mut rows: Vec<_> = totals.into_iter().collect();
        rows.sort_unstable_by_key(|(_, amount)| std::cmp::Reverse(*amount));
        Value::Array(
            rows.into_iter()
                .take(10)
                .map(|(name, n)| {
                    let value = if metric == "ram" {
                        n as f64
                    } else {
                        (100.0 * n as f64 / denominator).min(100.0)
                    };
                    json!({"name":name,"value":value})
                })
                .collect(),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn reads_ticks_and_identity_despite_parentheses() {
        assert_eq!(
            process("10 (app ) name) R 1 2 3 4 5 6 7 8 9 10 8 4 2 1 0 0 0 0 55"),
            Some(("app ) name", 12, "55"))
        );
    }
    #[test]
    fn counts_a_shared_drm_client_once() {
        let mut map = HashMap::new();
        let sample = "drm-pdev: 01:00\ndrm-client-id: 8\ndrm-engine-render: 950 ns\ndrm-engine-capacity-render: 1";
        for pci in ["00:00", "01:00", "01:00"] {
            engines(sample, pci, &mut map);
        }
        assert_eq!(map, HashMap::from([("8:render".into(), 950)]));
    }
}

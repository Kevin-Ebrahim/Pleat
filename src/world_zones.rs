use anyhow::Result;
use jiff::{Timestamp, tz::TimeZone};
use serde_json::{Value, json};
use std::{collections::HashMap, fs, process::ExitCode};

fn degrees(value: &str, digits: usize) -> Option<f64> {
    let sign = if value.starts_with('-') { -1.0 } else { 1.0 };
    let d = value.get(1..=digits)?.parse::<f64>().ok()?;
    let m = value.get(digits + 1..digits + 3)?.parse::<f64>().ok()?;
    let s = value.get(digits + 3..)?.parse::<f64>().unwrap_or_default();
    Some(sign * (d + m / 60.0 + s / 3600.0))
}

fn coordinates(value: &str) -> Option<[f64; 2]> {
    let split = value.get(1..)?.find(['+', '-'])? + 1;
    Some([degrees(&value[..split], 2)?, degrees(&value[split..], 3)?])
}

// Send a compact transition table once. A drag can then cross midnight
// and daylight-saving boundaries without starting processes for each frame.
fn offsets(zone: &TimeZone, now: Timestamp) -> Vec<(i64, i32)> {
    let start = Timestamp::from_second(now.as_second() - 4 * 86400).unwrap();
    let mut rules = vec![(start.as_second() / 60, zone.to_offset(start).seconds() / 60)];
    for change in zone.following(start) {
        if change.timestamp().as_second() > now.as_second() + 4 * 86400 {
            break;
        }
        rules.push((
            change.timestamp().as_second() / 60,
            change.offset().seconds() / 60,
        ));
    }
    rules
}

pub fn print_catalog() -> Result<ExitCode> {
    let codes = fs::read_to_string("/usr/share/zoneinfo/iso3166.tab").unwrap_or_default();
    let countries: HashMap<_, _> = codes
        .lines()
        .filter_map(|line| line.split_once('\t'))
        .collect();
    let now = Timestamp::now();
    let mut cities = HashMap::<String, Value>::new();
    for line in fs::read_to_string("/usr/share/zoneinfo/zone.tab")?.lines() {
        if line.starts_with('#') {
            continue;
        }
        let mut fields = line.split('\t');
        let (Some(country), Some(point), Some(id)) = (fields.next(), fields.next(), fields.next())
        else {
            continue;
        };
        let Ok(zone) = TimeZone::get(id) else {
            continue;
        };
        cities.insert(id.to_owned(), json!({
            "country": countries.get(country), "point": coordinates(point), "rules": offsets(&zone, now)
        }));
    }
    let local = TimeZone::system();
    let id = local.iana_name().unwrap_or("Local time");
    cities
        .entry(id.to_owned())
        .or_insert_with(|| json!({"rules":offsets(&local, now)}));
    println!("{}", json!({"local":id,"cities":cities}));
    Ok(ExitCode::SUCCESS)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_zone_tab_positions_with_and_without_seconds() {
        assert_eq!(coordinates("-2615+02800"), Some([-26.25, 28.0]));
        assert_eq!(
            coordinates("+404230-0740024")
                .unwrap()
                .map(|v| (v * 3600.0).round() as i32),
            [146550, -266424]
        );
    }

    #[test]
    fn includes_transitions_on_either_side_of_now() {
        let zone = TimeZone::get("America/New_York").unwrap();
        let jump: Timestamp = "2026-03-08T07:00:00Z".parse().unwrap();
        for hours in [-24, 24] {
            let now = Timestamp::from_second(jump.as_second() + hours * 3600).unwrap();
            let rules = offsets(&zone, now);
            assert_eq!(rules[0].1, -300);
            assert_eq!(rules[1], (jump.as_second() / 60, -240));
        }
    }
}

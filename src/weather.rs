use anyhow::{Context, Result, ensure};
use jiff::{Timestamp, tz::TimeZone};
use serde::{Deserialize, Serialize};
use std::{process::ExitCode, time::Duration};

#[derive(Deserialize)]
struct Response {
    timezone: String,
    current: Current,
    hourly: Hourly,
    daily: Daily,
    minutely_15: Option<Rain>,
}

#[derive(Deserialize)]
struct Current {
    time: i64,
    temperature_2m: f64,
    weather_code: u8,
    is_day: u8,
    wind_speed_10m: f64,
    rain: Option<f64>,
    showers: Option<f64>,
}

#[derive(Deserialize)]
struct Hourly {
    time: Vec<i64>,
    temperature_2m: Vec<f64>,
    weather_code: Vec<u8>,
    is_day: Vec<u8>,
    wind_speed_10m: Vec<f64>,
    precipitation_probability: Vec<Option<u8>>,
}

#[derive(Deserialize)]
struct Daily {
    time: Vec<i64>,
    temperature_2m_min: Vec<f64>,
    temperature_2m_max: Vec<f64>,
    weather_code: Vec<u8>,
}

#[derive(Deserialize)]
struct Rain {
    time: Vec<i64>,
    rain: Vec<Option<f64>>,
    showers: Vec<Option<f64>>,
}

#[derive(Serialize)]
struct Reading {
    time: i64,
    hour: i8,
    temperature: i32,
    code: u8,
    daylight: bool,
    wind: i32,
    chance: Option<u8>,
}

#[derive(Serialize)]
struct Day {
    name: String,
    low: i32,
    high: i32,
    code: u8,
    hours: Vec<Reading>,
}

#[derive(Serialize)]
struct Forecast {
    days: Vec<Day>,
    rain_at: Option<i64>,
}

impl Response {
    // Fifteen-minute amounts cover the interval ending at the timestamp.
    // Only announce a dry-to-wet transition, never ongoing rain or missing data.
    fn upcoming_rain(&self) -> Option<i64> {
        let now = &self.current;
        if now.rain? + now.showers? > 0.0 || now.weather_code >= 51 {
            return None;
        }
        let next = self.minutely_15.as_ref()?;
        for i in 1..=2 {
            let end = now.time + 900 * i;
            let index = next.time.iter().position(|&time| time == end)?;
            if next.rain.get(index)?.as_ref()? + next.showers.get(index)?.as_ref()? >= 0.1 {
                return Some(end);
            }
        }
        None
    }

    fn forecast(&self) -> Result<Forecast> {
        let zone = TimeZone::get(&self.timezone)?;
        let local = |time| Timestamp::from_second(time).map(|t| t.to_zoned(zone.clone()));
        let now = &self.current;
        let today = local(now.time)?;
        let h = &self.hourly;
        let d = &self.daily;
        ensure!(
            d.time.len() == 7
                && d.temperature_2m_min.len() == 7
                && d.temperature_2m_max.len() == 7
                && d.weather_code.len() == 7,
            "incomplete daily forecast"
        );
        let n = h.time.len();
        ensure!(
            n == h.temperature_2m.len()
                && n == h.weather_code.len()
                && n == h.is_day.len()
                && n == h.wind_speed_10m.len()
                && n == h.precipitation_probability.len()
                && h.time.windows(2).all(|w| w[0] < w[1]),
            "incomplete hourly forecast"
        );

        let mut days = Vec::new();
        let mut index = h.time.partition_point(|&time| time <= now.time);
        for day in 0..7 {
            let date = today
                .date()
                .checked_add(jiff::Span::new().days(day as i64))?;
            let mut hours = Vec::new();
            if day == 0 {
                hours.push(Reading {
                    time: now.time,
                    hour: today.hour(),
                    temperature: now.temperature_2m.round() as i32,
                    code: now.weather_code,
                    daylight: now.is_day == 1,
                    wind: now.wind_speed_10m.round() as i32,
                    chance: h.precipitation_probability.get(index).copied().flatten(),
                });
            }
            while index < n {
                let at = local(h.time[index])?;
                if at.date() != date {
                    break;
                }
                hours.push(Reading {
                    time: h.time[index],
                    hour: at.hour(),
                    temperature: h.temperature_2m[index].round() as i32,
                    code: h.weather_code[index],
                    daylight: h.is_day[index] == 1,
                    wind: h.wind_speed_10m[index].round() as i32,
                    chance: h.precipitation_probability[index],
                });
                index += 1;
            }
            ensure!(!hours.is_empty(), "missing forecast for {date}");
            days.push(Day {
                name: if day == 0 {
                    "Today".into()
                } else {
                    date.strftime("%a").to_string()
                },
                low: d.temperature_2m_min[day].round() as i32,
                high: d.temperature_2m_max[day].round() as i32,
                code: d.weather_code[day],
                hours,
            });
        }
        Ok(Forecast {
            days,
            rain_at: self.upcoming_rain(),
        })
    }
}

pub fn print_forecast(latitude: f64, longitude: f64) -> Result<ExitCode> {
    ensure!(
        (-90.0..=90.0).contains(&latitude) && (-180.0..=180.0).contains(&longitude),
        "invalid weather coordinates"
    );
    let url = format!(
        "https://api.open-meteo.com/v1/forecast?latitude={latitude}&longitude={longitude}&timezone=auto\
        &current=temperature_2m,weather_code,wind_speed_10m,is_day,rain,showers\
        &hourly=temperature_2m,weather_code,wind_speed_10m,is_day,precipitation_probability\
        &daily=temperature_2m_max,temperature_2m_min,weather_code\
        &minutely_15=rain,showers&forecast_minutely_15=6&timeformat=unixtime"
    );
    let response: Response = request(&url, &[])?;
    println!("{}", serde_json::to_string(&response.forecast()?)?);
    Ok(ExitCode::SUCCESS)
}

#[derive(Deserialize)]
struct Search {
    #[serde(default)]
    results: Vec<City>,
}

#[derive(Deserialize, Serialize)]
struct City {
    id: u64,
    name: String,
    admin1: Option<String>,
    country: Option<String>,
    latitude: f64,
    longitude: f64,
}

pub fn print_cities(name: &str) -> Result<ExitCode> {
    let name = name.trim();
    ensure!(
        (2..=128).contains(&name.chars().count()),
        "invalid city name"
    );
    let search: Search = request(
        "https://geocoding-api.open-meteo.com/v1/search",
        &[("name", name), ("count", "10")],
    )?;
    println!("{}", serde_json::to_string(&search.results)?);
    Ok(ExitCode::SUCCESS)
}

fn request<T: serde::de::DeserializeOwned>(url: &str, params: &[(&str, &str)]) -> Result<T> {
    let config = ureq::Agent::config_builder()
        .https_only(true)
        .timeout_global(Some(Duration::from_secs(15)))
        .build();
    let mut request = ureq::Agent::new_with_config(config).get(url);
    for (key, value) in params {
        request = request.query(key, value);
    }
    let body = request
        .call()
        .context("weather request failed")?
        .body_mut()
        .with_config()
        .limit(512 * 1024)
        .read_to_vec()?;
    Ok(serde_json::from_slice(&body)?)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn sample() -> Response {
        // Local Sunday 23:45. The next hour belongs to Monday in Johannesburg.
        let midnight = 1797717600_i64;
        let now = midnight + 23 * 3600 + 45 * 60;
        serde_json::from_value(json!({
            "timezone":"Africa/Johannesburg",
            "current":{"time":now,"temperature_2m":18.2,"is_day":0,"wind_speed_10m":5.0,"weather_code":2,"rain":0,"showers":0},
            "minutely_15":{"time":[now,now+900,now+1800],"rain":[0,0,0.1],"showers":[0,0,0]},
            "daily":{"time":(0..7).map(|i|midnight+i*86400).collect::<Vec<_>>(),
                "temperature_2m_min":vec![12;7],"temperature_2m_max":vec![20;7],"weather_code":vec![2;7]},
            "hourly":{"time":(0..168).map(|i|midnight+i*3600).collect::<Vec<_>>(),
                "temperature_2m":vec![18.5;168],"is_day":vec![0;168],"wind_speed_10m":vec![6;168],
                "weather_code":vec![2;168],"precipitation_probability":vec![None::<u8>;168]}
        })).unwrap()
    }

    #[test]
    fn separates_current_conditions_from_future_local_hours() {
        let mut data = sample();
        let forecast = data.forecast().unwrap();
        assert_eq!(forecast.days[0].hours.len(), 1);
        assert_eq!(forecast.days[0].hours[0].hour, 23);
        assert_eq!(forecast.days[1].hours[0].hour, 0);
        assert_eq!(forecast.days[1].name, "Mon");
        assert_eq!(forecast.days[1].hours[0].chance, None);
        assert_eq!(forecast.days[6].hours.len(), 24);
        data.hourly.weather_code.pop();
        assert!(data.forecast().is_err());
    }

    #[test]
    fn only_reports_imminent_rain_after_a_dry_reading() {
        let mut data = sample();
        assert_eq!(data.upcoming_rain(), Some(data.current.time + 1800));
        data.minutely_15.as_mut().unwrap().showers[1] = Some(0.4);
        assert_eq!(data.upcoming_rain(), Some(data.current.time + 900));
        data.current.rain = Some(0.1);
        assert_eq!(data.upcoming_rain(), None);
        data.current.rain = Some(0.0);
        data.minutely_15.as_mut().unwrap().rain.clear();
        assert_eq!(data.upcoming_rain(), None);
    }
}

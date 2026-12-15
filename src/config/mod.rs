mod layout;
mod styles;
mod theme;
mod yaml;

use crate::{
    Files, Object,
    widgets::{Catalog, Widget},
};
use anyhow::{Context, Result};
use serde::Serialize;
use serde_json::Value;
use std::path::Path;
pub(crate) use {layout::Layout, styles::Scope, theme::hex, yaml::read};

#[derive(Serialize)]
pub struct Configuration {
    pub(crate) theme: Value,
    pub(crate) bar: Object,
    pub(crate) islands: Vec<Value>,
    pub widgets: Vec<Widget>,
    pub(crate) auxiliary: Vec<Widget>,
    pub(crate) reduced: bool,
    pub(crate) trackpad_speed: f64,
}

pub(crate) fn trackpad_speed(value: &Value) -> Result<f64> {
    value
        .as_f64()
        .filter(|speed| *speed > 0.0)
        .context("trackpad_speed must be a positive number")
}

#[derive(Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Outcome {
    Config(Box<Configuration>),
    Error(String),
}

#[derive(Serialize)]
pub struct Snapshot<'a> {
    path: &'a Path,
    #[serde(flatten)]
    pub outcome: Outcome,
    watch: Files,
}

pub fn snapshot<'a>(path: &'a Path, defaults: &Path) -> Snapshot<'a> {
    let mut files = Files::from([path.to_owned()]);
    let outcome = match Catalog::open(path, defaults, &mut files)
        .and_then(|catalog| catalog.load(&mut files))
    {
        Ok(config) => Outcome::Config(Box::new(config)),
        Err(e) => Outcome::Error(format!("{e:#}")),
    };
    // FileView can watch a missing file only if its parent exists.
    let watch = files
        .into_iter()
        .map(|mut p| {
            while p.parent().is_some_and(|parent| !parent.exists()) && p.pop() {}
            p
        })
        .collect();
    Snapshot {
        path,
        outcome,
        watch,
    }
}

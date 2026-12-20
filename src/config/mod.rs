mod compose;
mod diagnostic;
mod edits;
mod layout;
mod path;
mod profiles;
mod runtime;
pub(crate) mod schema;
pub use schema::{fragment_schema, layout_schema, widget_schema};
mod document;
mod styles;
mod theme;

use crate::{
    Files, Object,
    widgets::{Analysis, Catalog, Failure, Inspection, View, Widget},
};
use serde::Serialize;
use serde_json::Value;
use std::path::Path;
pub(crate) use {
    diagnostic::{Diagnostic, Field, FileContext, closest, suggestion},
    document::{Document, Location, decode, read},
    layout::Layout,
    schema::Scope,
    theme::hex,
};

pub use diagnostic::Site;
pub use schema::settings::RejectedSetting;

#[derive(Serialize)]
pub struct Configuration {
    #[serde(skip_serializing_if = "Option::is_none")]
    pub profile: Option<String>,
    pub(crate) theme: Value,
    pub(crate) bar: Object,
    pub(crate) islands: Vec<Value>,
    pub widgets: Vec<Widget>,
    pub(crate) auxiliary: Vec<Widget>,
    pub(crate) reduced: bool,
    pub(crate) trackpad_speed: f64,
}

impl Configuration {
    pub fn widget(&self, id: &str) -> Option<&Widget> {
        self.widgets
            .iter()
            .chain(&self.auxiliary)
            .find(|widget| widget.id == id)
    }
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
    pub watch: Files,
    #[serde(skip)]
    pub rejected: Option<RejectedSetting>,
    #[serde(skip)]
    pub inspection: Inspection,
}

pub fn snapshot<'a>(path: &'a Path, defaults: &Path, profile: Option<&str>) -> Snapshot<'a> {
    load(path, View::Active, |files, selected| {
        Catalog::open(path, defaults, files, profile, selected)
    })
}

pub fn check_layout(path: &Path, defaults: &Path, profile: Option<&str>) -> Inspection {
    load(path, View::Check, |files, selected| {
        Catalog::open(path, defaults, files, profile, selected)
    })
    .inspection
}

pub fn widget_snapshot(path: &Path) -> Snapshot<'_> {
    widget_snapshot_with(path, &[])
}

pub fn widget_snapshot_with<'a>(path: &'a Path, overrides: &[String]) -> Snapshot<'a> {
    let mut original = None;
    let mut snapshot = load(path, View::Active, |files, _| {
        Catalog::standalone(path, "omarchy", files, overrides, |file| {
            let (_, source) = original.insert((file.to_owned(), document::read_source(file)?));
            document::decode(file, source)
        })
    });
    if let Some((file, source)) = original {
        snapshot.inspection.attach_source(file, &source);
    }
    snapshot
}

pub fn validate_starter(path: &Path) -> anyhow::Result<()> {
    let mut files = Files::new();
    Catalog::standalone(path, "custom", &mut files, &[], read)?
        .analyze(&mut files, View::Active)
        .inspection
        .validate()
}

fn load<'a>(
    path: &'a Path,
    view: View,
    open: impl FnOnce(&mut Files, &mut Option<String>) -> anyhow::Result<Catalog>,
) -> Snapshot<'a> {
    let mut files = Files::from([path.to_owned()]);
    let mut profile = None;
    let Analysis {
        inspection,
        outcome,
    } = match open(&mut files, &mut profile) {
        Ok(catalog) => catalog.analyze(&mut files, view),
        Err(error) => {
            let mut inspection = Inspection {
                profile,
                ..Default::default()
            };
            inspection.record(Failure::Layout, error);
            Analysis {
                outcome: Outcome::Error(inspection.errors[0].to_string()),
                inspection,
            }
        }
    };
    let rejected = inspection
        .errors
        .first()
        .and_then(|error| error.rejected_setting())
        .cloned();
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
        rejected,
        inspection,
    }
}

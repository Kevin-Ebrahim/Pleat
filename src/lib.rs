use anyhow::{Context, Result, ensure};
use serde_json::{Map, Value};
use std::{collections::BTreeSet, env, path::PathBuf};

mod assets;
mod config;
mod widgets;
pub use assets::{asset_version, file_url};
pub use config::schema::settings::literal;
pub use config::{
    Outcome, RejectedSetting, Site, Snapshot, check_layout, fragment_schema, layout_schema,
    snapshot, validate_starter, widget_schema, widget_snapshot, widget_snapshot_with,
};
pub use widgets::{
    Assessment, ChangeProblem, Definition, DefinitionInfo, Entry, Excerpt, Failure, Inspection,
    Instance, LayoutError, Listing, Lookup, Origin, Reference, ReferenceKind, Standalone, Usage,
    Widget, WidgetChange, WidgetSuggestion, catalogue, entries, inspect, lookup, render_error,
    usage, valid_widget_id, validate_widget_change,
};

type Object = Map<String, Value>;
type Files = BTreeSet<PathBuf>;

pub fn sha256_hex(data: &[u8]) -> String {
    use sha2::{Digest, Sha256};
    use std::fmt::Write;
    let mut value = String::with_capacity(64);
    for byte in Sha256::digest(data) {
        write!(value, "{byte:02x}").unwrap();
    }
    value
}

pub fn xdg(key: &str, fallback: &str) -> PathBuf {
    env::var_os(key)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| env::home_dir().unwrap_or_default().join(fallback))
}

fn mapping<'a>(v: &'a Value, path: &str) -> Result<&'a Object> {
    v.as_object()
        .with_context(|| format!("{path} must be a mapping"))
}

fn section<'a>(obj: &'a Object, key: &str, path: &str) -> Result<&'a Object> {
    static EMPTY: std::sync::LazyLock<Object> = std::sync::LazyLock::new(Object::new);
    match obj.get(key) {
        Some(v) => mapping(v, path),
        None => Ok(&EMPTY),
    }
}

fn fields(obj: &Object, path: &str, allowed: &[&str]) -> Result<()> {
    for key in obj.keys() {
        ensure!(
            allowed.contains(&key.as_str()),
            "{path}: unknown option '{key}'"
        );
    }
    Ok(())
}

fn text<'a>(obj: &'a Object, key: &str, default: &'a str) -> Result<&'a str> {
    match obj.get(key) {
        Some(v) => v
            .as_str()
            .filter(|s| !s.trim().is_empty())
            .with_context(|| format!("{key} must be nonempty text")),
        None => Ok(default),
    }
}

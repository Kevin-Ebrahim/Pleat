use anyhow::{Context, Result, ensure};
use serde_json::{Map, Value};
use std::{
    collections::BTreeSet,
    env, fs,
    path::{Path, PathBuf},
};

mod controls;
mod icons;
mod layout;
mod styles;
mod theme;
mod widgets;
pub use widgets::{Catalog, snapshot};

pub type Object = Map<String, Value>;
pub type Files = BTreeSet<PathBuf>;

pub fn xdg(key: &str, fallback: &str) -> PathBuf {
    env::var_os(key)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| env::home_dir().unwrap_or_default().join(fallback))
}

pub fn read(path: &Path) -> Result<Object> {
    let source = fs::read_to_string(path).with_context(|| path.display().to_string())?;
    // Single-letter icon glyphs such as N and Y must remain text.
    let options = serde_saphyr::options! { strict_booleans: true, with_snippet: false };
    match serde_saphyr::from_str_with_options(&source, options) {
        Err(serde_saphyr::Error::DuplicateMappingKey { key, location, .. }) => {
            anyhow::bail!(
                "{}: line {}: duplicate key '{}'",
                path.display(),
                location.line(),
                key.unwrap_or_default()
            );
        }
        result => result.with_context(|| path.display().to_string()),
    }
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

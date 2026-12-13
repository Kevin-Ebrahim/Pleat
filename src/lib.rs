use anyhow::{Context, Result, ensure};
use serde_json::{Map, Value};
use std::{collections::BTreeSet, env, path::PathBuf};

mod assets;
mod controls;
mod icons;
mod layout;
mod styles;
mod theme;
mod widgets;
mod yaml;
pub use widgets::{Catalog, snapshot};
use yaml::read;

type Object = Map<String, Value>;
pub type Files = BTreeSet<PathBuf>;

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

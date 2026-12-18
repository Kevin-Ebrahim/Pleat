// A reset selects names in the inherited document. Only the resolved path
// contains indices, and those are valid until the next edit.
use crate::Object;
use anyhow::{Context, Result, bail, ensure};
use serde_json::{Deserializer, Value};

pub(super) enum Step {
    Key(String),
    Index(usize),
}

fn select<'a, 'p, T>(
    path: &'p str,
    names: impl Iterator<Item = (&'a str, T)>,
    kind: &str,
) -> Result<(T, Option<&'p str>)> {
    let literal = if path.starts_with('"') {
        let mut quoted = Deserializer::from_str(path).into_iter::<String>();
        let name = quoted.next().context("expected a quoted name")??;
        Some((name, &path[quoted.byte_offset()..]))
    } else {
        None
    };
    let mut matches = names.filter_map(|(name, target)| {
        let suffix = match &literal {
            Some((key, rest)) => (key == name).then_some(*rest)?,
            None => path.strip_prefix(name)?,
        };
        let rest = if suffix.is_empty() {
            None
        } else {
            Some(suffix.strip_prefix('.')?)
        };
        Some((target, rest))
    });
    let target = matches
        .next()
        .with_context(|| format!("no inherited {kind} matching '{path}'"))?;
    ensure!(
        matches.next().is_none(),
        "ambiguous {kind}, double-quote the name in the reset path"
    );
    Ok(target)
}

pub(super) fn resolve(root: &Object, path: &str) -> Result<Vec<Step>> {
    let mut steps = Vec::new();
    let mut fields = root;
    let mut remaining = path;
    loop {
        let ((key, value), rest) = select(
            remaining,
            fields
                .iter()
                .map(|(key, value)| (key.as_str(), (key, value))),
            "setting",
        )?;
        steps.push(Step::Key(key.clone()));
        let Some(rest) = rest else { return Ok(steps) };
        ensure!(!rest.is_empty(), "expected a field name");
        match value {
            Value::Object(map) => {
                fields = map;
                remaining = rest;
            }
            Value::Array(items) if key == "islands" && steps.len() == 1 => {
                let names = items
                    .iter()
                    .enumerate()
                    .filter_map(|(i, v)| Some((v.get("id")?.as_str()?, i)));
                let (index, tail) = select(rest, names, "island ID")?;
                steps.push(Step::Index(index));
                fields = items[index].as_object().context("expected an island")?;
                remaining = tail
                    .filter(|s| !s.is_empty())
                    .context("expected a field after the island ID")?;
            }
            _ => bail!("expected a mapping"),
        }
    }
}

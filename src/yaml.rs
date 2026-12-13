use crate::Object;
use anyhow::{Context, Result, ensure};
use serde_saphyr::granit_parser::{Event, Parser, ScalarStyle};
use std::{borrow::Cow, fs, path::Path};

enum Container {
    Sequence,
    Key,
    Value,
}

// The JSON deserializer coerces all mapping keys to strings. Check them
// while YAML still distinguishes plain keys from quoted text. Keep the
// old loader's single-letter glyphs without losing yes/no and on/off.
fn normalize(source: &str) -> Result<Cow<'_, str>> {
    use Container::*;
    let mut stack = vec![];
    let mut output = String::new();
    let mut start = 0;
    for item in Parser::new_from_str(source) {
        let (event, span) = item?;
        let key = matches!(stack.last(), Some(Key));
        if event.is_node()
            && let Some(parent) = stack.last_mut()
        {
            *parent = match parent {
                Key => Value,
                Value => Key,
                Sequence => Sequence,
            };
        }
        match event {
            Event::SequenceStart(..) => stack.push(Sequence),
            Event::MappingStart(..) => stack.push(Key),
            Event::SequenceEnd | Event::MappingEnd => {
                stack.pop();
            }
            Event::Scalar(s, ScalarStyle::Plain, _, None)
                if matches!(&*s, "n" | "N" | "y" | "Y") =>
            {
                let range = span.byte_range().context("missing scalar range")?;
                output.push_str(&source[start..range.start]);
                output.push_str(&format!("'{s}'"));
                start = range.end;
            }
            Event::Scalar(s, ScalarStyle::Plain, _, None) if key => {
                ensure!(
                    serde_saphyr::from_str::<serde_json::Value>(&s).is_ok_and(|v| v.is_string()),
                    "line {}: expected a text key",
                    span.start.line()
                );
            }
            _ => {}
        }
    }
    if start == 0 {
        return Ok(Cow::Borrowed(source));
    }
    output.push_str(&source[start..]);
    Ok(Cow::Owned(output))
}

pub(super) fn read(path: &Path) -> Result<Object> {
    let source = fs::read_to_string(path).with_context(|| path.display().to_string())?;
    let source = normalize(&source).with_context(|| path.display().to_string())?;
    let options = serde_saphyr::options! { with_snippet: false };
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

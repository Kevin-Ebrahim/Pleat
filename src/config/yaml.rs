use crate::Object;
use anyhow::{Context, Result, ensure};
use serde_json::Value;
use serde_saphyr::granit_parser::{Event, Parser, ScalarStyle};
use std::{borrow::Cow, fs, path::Path};

enum Container {
    Sequence,
    Key,
    Value,
}

fn parse(source: &str) -> Result<Value, serde_saphyr::Error> {
    let options = serde_saphyr::options! {
        with_snippet: false, strict_booleans: true, legacy_octal_numbers: false
    };
    serde_saphyr::from_str_with_options(source, options)
}

// Most keys are unambiguous names. Check the rest using the same scalar
// rules as values before deserialising into a JSON map would stringify them.
fn text_key(key: &str) -> bool {
    if key.starts_with(|c: char| c.is_ascii_alphabetic())
        && key
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'-'))
    {
        return !["true", "false", "null"]
            .iter()
            .any(|word| key.eq_ignore_ascii_case(word));
    }
    parse(key).is_ok_and(|v| v.is_string())
}

// serde-saphyr falls back to float for padded decimal integers. Keep
// them usable for settings such as padding that require an integer.
fn padded_integer(s: &str) -> Option<String> {
    let digits = s.strip_prefix(['-', '+']).unwrap_or(s);
    if digits.len() > 1 && digits.starts_with('0') && digits.bytes().all(|b| b.is_ascii_digit()) {
        return s.parse::<i64>().ok().map(|n| n.to_string());
    }
    None
}

// Give each plain << its own key until expansion. Quoted "<<" is literal.
const MERGE_PREFIX: &str = "\0<<";

fn expand_merges(value: &mut Value) -> Result<()> {
    match value {
        Value::Array(items) => {
            for item in items {
                expand_merges(item)?;
            }
        }
        Value::Object(fields) => {
            for field in fields.values_mut() {
                expand_merges(field)?;
            }
            if !fields.keys().any(|key| key.starts_with(MERGE_PREFIX)) {
                return Ok(());
            }

            // Apply directives and their sources in file order. Explicit
            // fields win regardless of where they appeared in the mapping.
            let mut explicit = Object::new();
            for (key, value) in std::mem::take(fields) {
                if !key.starts_with(MERGE_PREFIX) {
                    explicit.insert(key, value);
                    continue;
                }
                let sources = match value {
                    Value::Array(items) => items,
                    other => vec![other],
                };
                for source in sources {
                    let Value::Object(mapping) = source else {
                        anyhow::bail!("expected a mapping in YAML merge");
                    };
                    fields.extend(mapping);
                }
            }
            fields.extend(explicit);
        }
        _ => {}
    }
    Ok(())
}

fn normalize(source: &str) -> Result<Cow<'_, str>> {
    use Container::*;
    let mut stack = vec![];
    let mut output = String::new();
    let mut start = 0;
    let mut merges = 0;
    let mut labels = false;
    let mut label_depth = None;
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
        // Workspace labels are keyed by ID. Quote plain decimal IDs here
        // so they share duplicate detection with quoted IDs.
        let label_map = labels && matches!(event, Event::MappingStart(..));
        labels = key && matches!(&event, Event::Scalar(name, ..) if name == "labels");
        match event {
            Event::SequenceStart(..) => stack.push(Sequence),
            Event::MappingStart(..) => {
                stack.push(Key);
                if label_map {
                    label_depth = Some(stack.len());
                }
            }
            Event::SequenceEnd | Event::MappingEnd => {
                if label_depth == Some(stack.len()) {
                    label_depth = None;
                }
                stack.pop();
            }
            Event::Scalar(s, _, _, _) if key && s.starts_with(MERGE_PREFIX) => {
                anyhow::bail!("line {}: reserved YAML key", span.start.line());
            }
            // Deserializing into a JSON value rejects explicit numeric
            // tags. Preserve explicit finite floats.
            Event::Scalar(s, _, _, Some(tag))
                if tag.handle == "tag:yaml.org,2002:"
                    && tag.original_handle == "!!"
                    && tag.suffix == "float" =>
            {
                ensure!(!key, "line {}: expected a text key", span.start.line());
                let decimal = s.replace('_', "");
                let number = decimal.parse::<f64>().context("invalid !!float")?;
                ensure!(number.is_finite(), "expected a finite !!float");
                let tag = span
                    .tag_start
                    .and_then(|m| m.byte_offset())
                    .context("missing float tag")?;
                let range = span.byte_range().context("missing scalar range")?;
                output.push_str(&source[start..tag]);
                output.push_str(
                    source[tag..range.start]
                        .strip_prefix("!!float")
                        .context("invalid float tag")?,
                );
                output.push_str(&serde_json::to_string(&number)?);
                start = range.end;
            }
            Event::Scalar(s, ScalarStyle::Plain, _, None) => {
                let replacement = if key && s == "<<" {
                    merges += 1;
                    serde_json::to_string(&format!("{MERGE_PREFIX}{merges}"))?
                } else if key
                    && label_depth == Some(stack.len())
                    && !s.is_empty()
                    && s.bytes().all(|c| c.is_ascii_digit())
                {
                    format!("'{s}'")
                } else if let Some(number) = padded_integer(&s) {
                    ensure!(!key, "line {}: expected a text key", span.start.line());
                    number
                } else {
                    ensure!(
                        !key || text_key(&s),
                        "line {}: expected a text key",
                        span.start.line()
                    );
                    continue;
                };
                let range = span.byte_range().context("missing scalar range")?;
                output.push_str(&source[start..range.start]);
                output.push_str(&replacement);
                start = range.end;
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

pub(crate) fn read(path: &Path) -> Result<Object> {
    let source = fs::read_to_string(path).with_context(|| path.display().to_string())?;
    let source = normalize(&source).with_context(|| path.display().to_string())?;
    match parse(&source) {
        Err(serde_saphyr::Error::DuplicateMappingKey { key, location, .. }) => {
            anyhow::bail!(
                "{}: line {}: duplicate key '{}'",
                path.display(),
                location.line(),
                key.unwrap_or_default()
            );
        }
        Ok(mut value) => {
            if source.contains("<<") {
                expand_merges(&mut value).with_context(|| path.display().to_string())?;
            }
            match value {
                Value::Object(mapping) => Ok(mapping),
                _ => anyhow::bail!("{} must be a mapping", path.display()),
            }
        }
        Err(error) => Err(error).with_context(|| path.display().to_string()),
    }
}

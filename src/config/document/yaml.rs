use super::{Document, Lines};
use crate::{Object, config::FileContext};
use anyhow::{Context, Result, ensure};
use serde_json::Value;
use serde_saphyr::granit_parser::{Event, Parser, ScalarStyle};
use std::{borrow::Cow, fs, path::Path};

#[derive(Debug)]
pub(crate) struct YamlLine(pub usize, String);

impl std::fmt::Display for YamlLine {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "line {}: {}", self.0, self.1)
    }
}

impl std::error::Error for YamlLine {}

enum Container {
    Sequence(usize),
    Mapping(Option<(String, usize)>),
}

struct Frame {
    name: String,
    lines: Lines,
    kind: Container,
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

// CLI numbers use the same scalar conversion and integer normalization as
// declarations. An argument is one literal, never a YAML document or tag.
pub(crate) fn argument_number(raw: &str) -> Option<Value> {
    let token = raw.trim();
    if token.is_empty()
        || !token
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'+' | b'-' | b'.' | b'_'))
    {
        return None;
    }
    parse(padded_integer(token).as_deref().unwrap_or(token))
        .ok()
        .filter(Value::is_number)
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

fn normalize<'a>(source: &'a str, lines: &mut Lines) -> Result<Cow<'a, str>> {
    use Container::*;
    let mut stack: Vec<Frame> = vec![];
    let mut output = String::new();
    let mut start = 0;
    let mut merges = 0;
    for item in Parser::new_from_str(source) {
        let (event, span) = item?;
        if matches!(event, Event::MappingEnd | Event::SequenceEnd) {
            let completed = stack.pop().context("unexpected end of YAML collection")?;
            if let Some(parent) = stack.last_mut() {
                parent
                    .lines
                    .children
                    .insert(completed.name, completed.lines);
            } else {
                *lines = completed.lines;
            }
            continue;
        }
        if !event.is_node() {
            continue;
        }
        let mut key = false;
        let mut label = false;
        let mut name = String::new();
        let mut line = span.start.line();
        if matches!(event, Event::MappingStart(..) | Event::SequenceStart(..)) {
            ensure!(
                stack.len() < 128,
                YamlLine(line, "YAML nesting exceeds 128 levels".into())
            );
        }
        if let Some(parent) = stack.last_mut() {
            match &mut parent.kind {
                Mapping(pending) => {
                    if let Some(field) = pending.take() {
                        (name, line) = field;
                    } else {
                        let Event::Scalar(s, ..) = &event else {
                            anyhow::bail!(YamlLine(line, "expected a text key".into()));
                        };
                        key = true;
                        label = parent.name == "labels";
                        *pending = Some((s.to_string(), line));
                    }
                }
                Sequence(index) => {
                    name = index.to_string();
                    *index += 1;
                }
            }
        }
        if !key {
            let location = Lines {
                line,
                ..lines.here()
            };
            let kind = match event {
                Event::MappingStart(..) => Some(Mapping(None)),
                Event::SequenceStart(..) => Some(Sequence(0)),
                _ => None,
            };
            if let Some(kind) = kind {
                stack.push(Frame {
                    name,
                    lines: location,
                    kind,
                });
            } else if let Some(parent) = stack.last_mut() {
                parent.lines.children.insert(name, location);
            }
        }
        match event {
            Event::Scalar(s, _, _, _) if key && s.starts_with(MERGE_PREFIX) => {
                anyhow::bail!(YamlLine(span.start.line(), "reserved YAML key".into()));
            }
            // Deserializing into a JSON value rejects explicit numeric
            // tags. Preserve explicit finite floats.
            Event::Scalar(s, _, _, Some(tag))
                if tag.handle == "tag:yaml.org,2002:"
                    && tag.original_handle == "!!"
                    && tag.suffix == "float" =>
            {
                ensure!(
                    !key,
                    YamlLine(span.start.line(), "expected a text key".into())
                );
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
                } else if label && !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit()) {
                    format!("'{s}'")
                } else if let Some(number) = padded_integer(&s) {
                    ensure!(
                        !key,
                        YamlLine(span.start.line(), "expected a text key".into())
                    );
                    number
                } else {
                    ensure!(
                        !key || text_key(&s),
                        YamlLine(span.start.line(), "expected a text key".into())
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

pub(crate) fn read(path: &Path) -> Result<Document> {
    decode(path, &read_source(path)?)
}

pub(crate) fn read_source(path: &Path) -> Result<String> {
    Ok(fs::read_to_string(path).map_err(|e| FileContext::read(path, e))?)
}

pub(crate) fn decode(path: &Path, source: &str) -> Result<Document> {
    let mut document = Document::new(path);
    let source = normalize(source, &mut document.lines).map_err(|e| FileContext::read(path, e))?;
    match parse(&source) {
        Err(serde_saphyr::Error::DuplicateMappingKey { key, location, .. }) => {
            let reason = format!("duplicate key '{}'", key.unwrap_or_default());
            Err(FileContext::read(path, YamlLine(location.line().try_into()?, reason)).into())
        }
        Ok(mut value) => {
            if source.contains("<<") {
                expand_merges(&mut value).map_err(|e| FileContext::read(path, e))?;
            }
            match value {
                Value::Object(fields) => {
                    document.value = fields;
                    Ok(document)
                }
                _ => anyhow::bail!("{} must be a mapping", path.display()),
            }
        }
        Err(error) => Err(FileContext::read(path, error).into()),
    }
}

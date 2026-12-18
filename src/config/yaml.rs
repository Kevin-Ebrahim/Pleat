use crate::Object;
use anyhow::{Context, Result, ensure};
use serde_json::Value;
use serde_saphyr::granit_parser::{Event, Parser, ScalarStyle};
use std::{borrow::Cow, collections::HashMap, fs, path::Path, rc::Rc};

pub(crate) struct Document {
    pub fields: Object,
    pub lines: Lines,
}

// Keep source locations out of the resolved settings. A child of an alias
// or merge can lack its own entry. In that case report the enclosing field.
pub(crate) struct Lines {
    pub(super) file: Rc<Path>,
    pub(super) line: usize,
    pub(super) children: HashMap<String, Lines>,
}

#[derive(Clone, Copy)]
pub(crate) struct Location<'a> {
    pub file: &'a Path,
    pub line: usize,
    node: Option<&'a Lines>,
}

impl Lines {
    pub(super) fn here(&self) -> Self {
        Self {
            file: self.file.clone(),
            line: self.line,
            children: HashMap::new(),
        }
    }

    pub(super) fn descend(&mut self, key: &str) -> &mut Self {
        let fallback = self.here();
        self.children.entry(key.to_owned()).or_insert(fallback)
    }

    pub(super) fn take(&mut self, key: &str) -> Self {
        self.children.remove(key).unwrap_or_else(|| self.here())
    }

    pub fn root(&self) -> Location<'_> {
        Location {
            file: &self.file,
            line: self.line,
            node: Some(self),
        }
    }
}

impl Location<'_> {
    pub fn child(self, key: &str) -> Self {
        let node = self.node.and_then(|n| n.children.get(key));
        Self {
            file: node.map_or(self.file, |n| &n.file),
            line: node.map_or(self.line, |n| n.line),
            node,
        }
    }
}

impl std::fmt::Display for Location<'_> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{}: line {}", self.file.display(), self.line)
    }
}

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
                "line {line}: YAML nesting exceeds 128 levels"
            );
        }
        if let Some(parent) = stack.last_mut() {
            match &mut parent.kind {
                Mapping(pending) => {
                    if let Some(field) = pending.take() {
                        (name, line) = field;
                    } else {
                        let Event::Scalar(s, ..) = &event else {
                            anyhow::bail!("line {line}: expected a text key");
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
                } else if label && !s.is_empty() && s.bytes().all(|c| c.is_ascii_digit()) {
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

pub(crate) fn read(path: &Path) -> Result<Document> {
    let source = fs::read_to_string(path).with_context(|| path.display().to_string())?;
    let mut lines = Lines {
        file: Rc::from(path),
        line: 1,
        children: HashMap::new(),
    };
    let source = normalize(&source, &mut lines).with_context(|| path.display().to_string())?;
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
                Value::Object(fields) => Ok(Document { fields, lines }),
                _ => anyhow::bail!("{} must be a mapping", path.display()),
            }
        }
        Err(error) => Err(error).with_context(|| path.display().to_string()),
    }
}

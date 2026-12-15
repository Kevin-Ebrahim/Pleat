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

// Ordinary setting names need no second parser. Let the YAML reader
// decide ambiguous scalars, including legacy booleans and numeric keys.
fn text_key(key: &str) -> bool {
    if key.starts_with(|c: char| c.is_ascii_alphabetic())
        && key
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, b'_' | b'-'))
        && !["true", "false", "yes", "no", "on", "off", "null"]
            .iter()
            .any(|word| key.eq_ignore_ascii_case(word))
    {
        return true;
    }
    serde_saphyr::from_str::<Value>(key).is_ok_and(|v| v.is_string())
}

// The original loader only recognised exponents on decimal fractions
// with a signed exponent. It also predates the 0o octal prefix.
fn legacy_text(s: &str) -> bool {
    if matches!(s, "n" | "N" | "y" | "Y") {
        return true;
    }
    let unsigned = s.strip_prefix(['+', '-']).unwrap_or(s);
    if let Some(octal) = unsigned.strip_prefix("0o") {
        return octal.bytes().all(|c| c.is_ascii_digit() || c == b'_');
    }
    if !unsigned.starts_with(|c: char| c.is_ascii_digit() || c == '.') {
        return false;
    }
    if s != unsigned && unsigned.starts_with('.') && s.parse::<f64>().is_ok() {
        return true;
    }
    if unsigned.starts_with('0') && unsigned.bytes().all(|b| b.is_ascii_digit()) {
        return unsigned.contains(['8', '9']);
    }
    let Some((mantissa, exponent)) = unsigned.split_once(['e', 'E']) else {
        return false;
    };
    (!mantissa.contains('.') || !exponent.starts_with(['+', '-'])) && s.parse::<f64>().is_ok()
}

fn decimal_digits(s: &str) -> bool {
    s.bytes().all(|b| b.is_ascii_digit() || b == b'_')
}

fn starts_with_digit(s: &str) -> bool {
    s.starts_with(|c: char| c.is_ascii_digit())
}

// Strip separators only inside a YAML decimal. An exponent, if present,
// needs a sign in the original loader and cannot contain separators.
fn decimal_with_separators(s: &str) -> Option<String> {
    if !s.contains('_') {
        return None;
    }
    let (whole, tail) = s.split_once('.')?;
    let fraction = if let Some((fraction, exponent)) = tail.split_once(['e', 'E']) {
        let power = exponent.strip_prefix(['+', '-'])?;
        if power.is_empty() || !power.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        fraction
    } else {
        tail
    };
    let digits = whole.strip_prefix(['+', '-']).unwrap_or(whole);
    let valid_start = if whole.is_empty() {
        starts_with_digit(fraction)
    } else {
        starts_with_digit(digits) && decimal_digits(digits)
    };
    (valid_start && decimal_digits(fraction)).then(|| s.replace('_', ""))
}

// YAML 1.1 treats 12:30 as 750 and 12:30.5 as 750.5. Only the final
// component may have a fraction. Keep the sign even when the first is zero.
fn sexagesimal(s: &str) -> Option<String> {
    let (first, rest) = s.split_once(':')?;
    let leading = first.strip_prefix(['+', '-']).unwrap_or(first);
    let (parts, fraction) = rest
        .split_once('.')
        .map_or((rest, None), |(n, f)| (n, Some(f)));
    if !starts_with_digit(leading)
        || !decimal_digits(leading)
        || (fraction.is_none() && leading.starts_with('0'))
    {
        return None;
    }
    let mut value = leading.replace('_', "").parse::<i64>().ok()?;
    for part in parts.split(':') {
        if part.len() > 2 || !part.bytes().all(|b| b.is_ascii_digit()) {
            return None;
        }
        let next = part.parse::<i64>().ok().filter(|n| *n < 60)?;
        value = value.checked_mul(60)?.checked_add(next)?;
    }
    let sign = if s.starts_with('-') { "-" } else { "" };
    let mut result = format!("{sign}{value}");
    if let Some(fraction) = fraction {
        if !decimal_digits(fraction) {
            return None;
        }
        result.push('.');
        result.push_str(&fraction.replace('_', ""));
    }
    Some(result)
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

// The JSON deserializer coerces all mapping keys to strings. Check them
// while YAML still distinguishes plain keys from quoted text. Keep the
// old loader's single-letter glyphs without losing yes/no and on/off.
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
            // tags. Keep !!float 1e3 numeric even though bare 1e3 is text.
            Event::Scalar(s, _, _, Some(tag))
                if tag.handle == "tag:yaml.org,2002:"
                    && tag.original_handle == "!!"
                    && tag.suffix == "float" =>
            {
                ensure!(!key, "line {}: expected a text key", span.start.line());
                let decimal = sexagesimal(&s).unwrap_or_else(|| s.replace('_', ""));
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
                } else if legacy_text(&s)
                    || (key
                        && label_depth == Some(stack.len())
                        && s.bytes().all(|c| c.is_ascii_digit()))
                {
                    format!("'{s}'")
                } else if let Some(number) = sexagesimal(&s).or_else(|| decimal_with_separators(&s))
                {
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
    let options = serde_saphyr::options! { with_snippet: false, legacy_octal_numbers: true };
    match serde_saphyr::from_str_with_options(&source, options) {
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

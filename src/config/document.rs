// Values and their YAML origins move together. Only this module reindexes
// the source tree or fills in missing locations from aliases and merges.
mod yaml;
pub(crate) use yaml::{YamlLine, argument_number, decode, read, read_source};

use super::path::{self, Step};
use crate::Object;
use anyhow::{Context, Result, bail};
use serde_json::Value;
use std::{collections::HashMap, path::Path, rc::Rc};

#[derive(Clone)]
pub(crate) struct Located<T> {
    value: T,
    lines: Lines,
}

pub(crate) type Document = Located<Object>;
pub(super) type Node = Located<Value>;

impl<T> Located<T> {
    pub fn value(&self) -> &T {
        &self.value
    }
    pub fn root(&self) -> Location<'_> {
        self.lines.root()
    }
    fn map<U>(self, f: impl FnOnce(T) -> U) -> Located<U> {
        Located {
            value: f(self.value),
            lines: self.lines,
        }
    }
    pub(crate) fn empty(&self) -> Document {
        Document {
            value: Object::new(),
            lines: self.lines.here(),
        }
    }
}

impl Node {
    pub(super) fn replace_text(self, text: &str) -> Result<Self> {
        Ok(self.into_text()?.map(|_| Value::String(text.to_owned())))
    }

    pub(super) fn into_text(self) -> Result<Located<String>> {
        let Value::String(value) = self.value else {
            bail!("{}: expected text", self.root())
        };
        Ok(Located {
            value,
            lines: self.lines,
        })
    }

    pub(crate) fn into_mapping(self) -> Result<Document> {
        let Value::Object(value) = self.value else {
            bail!("{}: expected a mapping", self.root())
        };
        Ok(Located {
            value,
            lines: self.lines,
        })
    }

    pub(super) fn into_items(mut self) -> Result<Vec<Node>> {
        let Value::Array(values) = self.value else {
            bail!("{}: expected a list", self.root())
        };
        Ok(values
            .into_iter()
            .enumerate()
            .map(|(i, value)| Located {
                value,
                lines: self.lines.take(&i.to_string()),
            })
            .collect())
    }

    pub(super) fn map_items(self, mut f: impl FnMut(usize, Node) -> Result<Node>) -> Result<Self> {
        let list = self.empty();
        let items = self
            .into_items()?
            .into_iter()
            .enumerate()
            .map(|(i, item)| f(i, item))
            .collect::<Result<_>>()?;
        Ok(list.into_list(items))
    }
}

impl Document {
    pub(super) fn generated(path: &Path, fields: Object) -> Self {
        Self::new(path).map(|_| fields)
    }

    pub(super) fn new(path: &Path) -> Self {
        Self {
            value: Object::new(),
            lines: Lines {
                file: Rc::from(path),
                line: 1,
                children: HashMap::new(),
            },
        }
    }

    pub(crate) fn only(&self, key: &str) -> Self {
        let mut single = self.empty();
        if let Some(value) = self.value.get(key) {
            single.value.insert(key.into(), value.clone());
            if let Some(lines) = self.lines.children.get(key) {
                single.lines.children.insert(key.into(), lines.clone());
            }
        }
        single
    }

    pub(crate) fn take(&mut self, key: &str) -> Option<Node> {
        let value = self.value.shift_remove(key)?;
        Some(Located {
            value,
            lines: self.lines.take(key),
        })
    }

    pub(super) fn insert(&mut self, key: &str, node: Node) {
        self.lines.children.insert(key.into(), node.lines);
        self.value.insert(key.into(), node.value);
    }

    pub(super) fn into_fields(mut self) -> impl Iterator<Item = (String, Node)> {
        self.value.into_iter().map(move |(key, value)| {
            let lines = self.lines.take(&key);
            (key, Located { value, lines })
        })
    }

    pub(super) fn into_node(self) -> Node {
        self.map(Value::Object)
    }

    pub(super) fn into_list(self, items: Vec<Node>) -> Node {
        let mut lines = self.lines.here();
        let values = items
            .into_iter()
            .enumerate()
            .map(|(i, node)| {
                lines.children.insert(i.to_string(), node.lines);
                node.value
            })
            .collect();
        Located {
            value: Value::Array(values),
            lines,
        }
    }

    pub(crate) fn overlay(&mut self, layer: Self) {
        overlay(
            &mut self.value,
            &mut self.lines,
            layer.value,
            layer.lines,
            usize::MAX,
        );
    }

    // Widget controls inherit one level of fields. In particular, selection
    // options replace the definition's entire option map.
    pub(crate) fn apply_overrides(&mut self, layer: Self) {
        if layer.value.is_empty() {
            return;
        }
        overlay(
            &mut self.value,
            &mut self.lines,
            layer.value,
            layer.lines,
            1,
        );
    }

    pub(crate) fn section(&self, key: &str) -> Result<Self> {
        let at = self.root().child(key);
        let value = crate::section(&self.value, key, key).with_context(|| at.to_string())?;
        Ok(Self {
            value: value.clone(),
            lines: self
                .lines
                .children
                .get(key)
                .cloned()
                .unwrap_or_else(|| self.lines.here()),
        })
    }

    pub(super) fn retain(&mut self, keep: impl Fn(&str) -> bool) {
        self.value.retain(|key, _| keep(key));
        self.lines
            .children
            .retain(|key, _| self.value.contains_key(key));
    }

    pub(super) fn map_fields(self, mut f: impl FnMut(&str, Node) -> Result<Node>) -> Result<Self> {
        let mut result = self.empty();
        for (key, field) in self.into_fields() {
            result.insert(&key, f(&key, field)?);
        }
        Ok(result)
    }

    pub(crate) fn into_value(self) -> Object {
        self.value
    }

    pub(super) fn reset(&mut self, path: &str) -> Result<(Vec<String>, Value)> {
        let steps = path::resolve(&self.value, path)?;
        let mut keys = Vec::new();
        let mut fields = &mut self.value;
        let mut lines = &mut self.lines;
        let mut steps = steps.iter().peekable();
        while let Some(Step::Key(key)) = steps.next() {
            keys.push(key.clone());
            if steps.peek().is_none() {
                let removed = fields.shift_remove(key).context("missing field")?;
                lines.children.remove(key);
                return Ok((keys, removed));
            }
            let mut value = fields.get_mut(key).context("missing field")?;
            lines = lines.descend(key);
            if let Some(Step::Index(i)) = steps.peek() {
                value = &mut value[*i];
                lines = lines.descend(&i.to_string());
                steps.next();
            }
            fields = value.as_object_mut().context("expected a mapping")?;
        }
        bail!("expected a field")
    }
}

// Keep source locations out of the resolved settings. A child of an alias
// or merge can lack its own entry. In that case report the enclosing field.
#[derive(Clone)]
struct Lines {
    file: Rc<Path>,
    line: usize,
    children: HashMap<String, Lines>,
}

#[derive(Clone, Copy)]
pub(crate) struct Location<'a> {
    pub file: &'a Path,
    pub line: usize,
    node: Option<&'a Lines>,
}

impl Lines {
    fn here(&self) -> Self {
        Self {
            file: self.file.clone(),
            line: self.line,
            children: HashMap::new(),
        }
    }

    fn descend(&mut self, key: &str) -> &mut Self {
        let fallback = self.here();
        self.children.entry(key.to_owned()).or_insert(fallback)
    }

    fn take(&mut self, key: &str) -> Self {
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

// A merged mapping keeps its declaration site for missing children. Only
// replacement values (including whole mappings) get a new source.
fn overlay(base: &mut Object, origins: &mut Lines, fields: Object, mut lines: Lines, depth: usize) {
    for (key, value) in fields {
        let source = lines.take(&key);
        if depth > 0
            && let Some(previous) = base.get_mut(&key).and_then(Value::as_object_mut)
            && let Value::Object(next) = value
        {
            let mut old = origins.take(&key);
            overlay(previous, &mut old, next, source, depth - 1);
            origins.children.insert(key, old);
        } else {
            origins.children.insert(key.clone(), source);
            base.insert(key, value);
        }
    }
}

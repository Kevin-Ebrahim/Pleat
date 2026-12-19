// Edits apply to earlier layout files, before widget and style defaults.
use super::{
    document::{Document, Located, Node},
    schema::{ADDITIONS, EditTarget, ISLAND, Section},
};
use crate::fields;
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;

pub(super) fn apply(
    base: &mut Document,
    layer: &mut Document,
    history: &mut super::compose::Resets,
) -> Result<()> {
    if let Some(resets) = layer.take("reset") {
        let at = resets.root();
        let paths = resets
            .value()
            .as_array()
            .with_context(|| format!("{at}: reset needs a list of field paths"))?;
        for (index, path) in paths.iter().enumerate() {
            let at = at.child(&index.to_string());
            let path = path
                .as_str()
                .filter(|p| !p.is_empty())
                .with_context(|| format!("{at}: expected a field path"))?;
            let (keys, removed) = base
                .reset(path)
                .with_context(|| format!("{at}: cannot reset '{path}'"))?;
            if keys.first().is_some_and(|k| k == "widgets") {
                history.push((keys, removed, at.at(format!("reset[{index}]")).site()));
            }
        }
    }
    if layer.value().get("islands").is_some_and(Value::is_object) {
        let edit = layer.take("islands").unwrap().into_mapping()?;
        let result = edit_list(base.take("islands"), edit, List::Islands)?;
        // Keep the result out of the fragment. Later files may still fill
        // a list that this edit emptied.
        base.insert("islands", result);
    }
    Ok(())
}

#[derive(Clone, Copy)]
enum List {
    Islands,
    Members,
}

impl List {
    fn additions(self, node: Node, key: &str) -> Result<Vec<Node>> {
        match self {
            Self::Members => {
                ADDITIONS.check_items(&node, key)?;
                node.into_items()
            }
            Self::Islands => {
                let items = node.into_items()?;
                for item in &items {
                    ISLAND.check_item(item, "islands")?;
                }
                Ok(items)
            }
        }
    }
}

enum Anchor {
    Before(Located<String>),
    After(Located<String>),
}

struct Insertion {
    anchor: Anchor,
    items: Vec<Node>,
}

struct Edits {
    remove: Vec<Located<String>>,
    insert: Vec<Insertion>,
    append: Vec<Node>,
    update: Option<Document>,
}

fn items(ops: &mut Document, key: &str) -> Result<Vec<Node>> {
    Ok(ops
        .take(key)
        .map(Node::into_items)
        .transpose()?
        .unwrap_or_default())
}

impl Edits {
    fn parse(ops: &mut Document, list: List) -> Result<Self> {
        ensure!(!ops.value().is_empty(), "empty list edit");
        fields(
            ops.value(),
            "list edit",
            match list {
                List::Islands => &["remove", "insert", "append", "update"],
                List::Members => &["remove", "insert", "append"],
            },
        )?;
        let remove = items(ops, "remove")?
            .into_iter()
            .map(Node::into_text)
            .collect::<Result<_>>()
            .context("remove needs a list of names")?;
        let mut insert = Vec::new();
        for item in items(ops, "insert")? {
            let mut spec = item
                .into_mapping()
                .context("insert needs a list of mappings")?;
            fields(spec.value(), "insert", &["before", "after", "items"])?;
            let anchor = match (spec.take("before"), spec.take("after")) {
                (Some(before), None) => Anchor::Before(before.into_text()?),
                (None, Some(after)) => Anchor::After(after.into_text()?),
                _ => bail!(
                    "{}: insert needs exactly one of before or after",
                    spec.root()
                ),
            };
            let items =
                list.additions(spec.take("items").context("insert needs items")?, "items")?;
            insert.push(Insertion { anchor, items });
        }
        let append = ops
            .take("append")
            .map(|node| list.additions(node, "append"))
            .transpose()?
            .unwrap_or_default();
        let update = ops
            .take("update")
            .map(Node::into_mapping)
            .transpose()
            .context("update needs a mapping of island IDs")?;
        Ok(Self {
            remove,
            insert,
            append,
            update,
        })
    }
}

fn index(list: &[Node], name: &str) -> Result<usize> {
    let mut matches = list
        .iter()
        .enumerate()
        .filter(|(_, item)| item.value().get("id").unwrap_or(item.value()) == name);
    let (i, _) = matches
        .next()
        .with_context(|| format!("no item named '{name}'"))?;
    ensure!(matches.next().is_none(), "ambiguous item '{name}'");
    Ok(i)
}

fn edit_list(previous: Option<Node>, mut ops: Document, list: List) -> Result<Node> {
    let edits = Edits::parse(&mut ops, list).with_context(|| ops.root().to_string())?;
    let mut list = previous
        .filter(|old| old.value().is_array())
        .with_context(|| format!("{}: list edits need an inherited list", ops.root()))?
        .into_items()?;
    for item in edits.remove {
        let i = index(&list, item.value()).with_context(|| format!("{}: remove", item.root()))?;
        list.remove(i);
    }
    for insertion in edits.insert {
        let (anchor, offset) = match insertion.anchor {
            Anchor::Before(node) => (node, 0),
            Anchor::After(node) => (node, 1),
        };
        let i = index(&list, anchor.value())
            .with_context(|| format!("{}: insert", anchor.root()))?
            + offset;
        list.splice(i..i, insertion.items);
    }
    list.extend(edits.append);
    if let Some(changes) = edits.update {
        for (id, patch) in changes.into_fields() {
            let i = index(&list, &id).with_context(|| format!("{}: update", patch.root()))?;
            let patch = patch
                .into_mapping()
                .with_context(|| format!("update.{id} needs a mapping"))?;
            ensure!(
                !patch.value().contains_key("id"),
                "{}: update.{id} cannot rename an island",
                patch.root().child("id")
            );
            let island = list.remove(i).into_mapping()?;
            let updated = update(island, patch, ISLAND, &format!("islands[{i}]"))
                .with_context(|| format!("update.{id}"))?;
            list.insert(i, updated.into_node());
        }
    }
    Ok(ops.into_list(list))
}

fn update(mut base: Document, patch: Document, section: Section, path: &str) -> Result<Document> {
    let mut layer = patch.empty();
    for (key, value) in patch.into_fields() {
        if let Some(target) = value
            .value()
            .as_object()
            .and_then(|map| section.edit_target(&key, map))
        {
            let previous = base.take(&key);
            let changes = value.into_mapping()?;
            let updated = match target {
                EditTarget::List => edit_list(previous, changes, List::Members),
                EditTarget::Nested(child) => {
                    let nested = match previous {
                        Some(old) if old.value().is_object() => old.into_mapping()?,
                        _ => changes.empty(),
                    };
                    update(nested, changes, child, &format!("{path}.{key}"))
                        .map(Document::into_node)
                }
            }
            .with_context(|| key.clone())?;
            base.insert(&key, updated);
        } else {
            layer.insert(&key, value);
        }
    }
    // Direct replacements still have to be valid in the file that supplied them.
    section.fragment(&layer, path)?;
    base.overlay(layer);
    Ok(base)
}

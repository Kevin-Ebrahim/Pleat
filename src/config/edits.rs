// Edits apply to earlier layout files, before widget and style defaults.
use super::{
    document::{Document, Node},
    schema::ISLAND,
};
use crate::fields;
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;

pub(super) fn apply(base: &mut Document, layer: &mut Document) -> Result<()> {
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
            base.reset(path)
                .with_context(|| format!("{at}: cannot reset '{path}'"))?;
        }
    }
    if layer.value().get("islands").is_some_and(Value::is_object) {
        let edit = layer.take("islands").unwrap().into_mapping()?;
        let result = edit_list(base.take("islands"), edit, List::Islands)?;
        layer.insert("islands", result);
    }
    Ok(())
}

#[derive(Clone, Copy)]
enum List {
    Islands,
    Members,
}

enum Anchor {
    Before(Node),
    After(Node),
}

struct Insertion {
    anchor: Anchor,
    items: Vec<Node>,
}

struct Edits {
    remove: Vec<Node>,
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
        let remove = items(ops, "remove")?;
        let mut insert = Vec::new();
        for item in items(ops, "insert")? {
            let mut spec = item
                .into_mapping()
                .context("insert needs a list of mappings")?;
            fields(spec.value(), "insert", &["before", "after", "items"])?;
            let anchor = match (spec.take("before"), spec.take("after")) {
                (Some(before), None) => Anchor::Before(before),
                (None, Some(after)) => Anchor::After(after),
                _ => bail!(
                    "{}: insert needs exactly one of before or after",
                    spec.root()
                ),
            };
            let items = spec
                .take("items")
                .context("insert needs items")?
                .into_items()?;
            insert.push(Insertion { anchor, items });
        }
        let append = items(ops, "append")?;
        if let List::Islands = list {
            for item in append
                .iter()
                .chain(insert.iter().flat_map(|insertion| &insertion.items))
            {
                let island = item
                    .value()
                    .as_object()
                    .with_context(|| item.root().at("islands").error("expected an island"))?;
                ISLAND.check(island, item.root(), "islands")?;
            }
        }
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
        .context("list edits need an inherited list")?
        .into_items()?;
    for item in edits.remove {
        let name = item
            .value()
            .as_str()
            .with_context(|| format!("{}: remove needs a list of names", item.root()))?;
        let i = index(&list, name).with_context(|| format!("{}: remove", item.root()))?;
        list.remove(i);
    }
    for insertion in edits.insert {
        let (anchor, offset) = match insertion.anchor {
            Anchor::Before(node) => (node, 0),
            Anchor::After(node) => (node, 1),
        };
        let name = anchor
            .value()
            .as_str()
            .context("expected a name for before or after")?;
        let i = index(&list, name).with_context(|| format!("{}: insert", anchor.root()))? + offset;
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
                "update.{id} cannot rename an island"
            );
            let island = list.remove(i).into_mapping()?;
            let updated = update(island, patch).with_context(|| format!("update.{id}"))?;
            list.insert(i, updated.into_node());
        }
    }
    Ok(ops.into_list(list))
}

// A map of left and right slots replaces a flat activity list. A mapping
// of edits can instead modify the existing list on either side.
fn update(mut base: Document, patch: Document) -> Result<Document> {
    let mut layer = patch.empty();
    for (key, mut value) in patch.into_fields() {
        if value.value().is_object()
            && let Some(old) = base.value().get(&key)
        {
            if matches!(key.as_str(), "dynamic" | "activities") && old.is_object() {
                let nested = base.take(&key).unwrap().into_mapping()?;
                value = update(nested, value.into_mapping()?)?.into_node();
            } else if old.is_array()
                && matches!(
                    key.as_str(),
                    "widgets" | "activities" | "feedback" | "left" | "right"
                )
                && !(key == "activities"
                    && (value.value().get("left").is_some()
                        || value.value().get("right").is_some()))
            {
                value = edit_list(base.take(&key), value.into_mapping()?, List::Members)
                    .with_context(|| key.clone())?;
            }
        }
        layer.insert(&key, value);
    }
    base.overlay(layer);
    Ok(base)
}

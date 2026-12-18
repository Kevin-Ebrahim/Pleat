// Edits operate only on values supplied by earlier layout files. Widget
// definitions and style defaults are resolved after composition.
use super::{
    compose::overlay,
    yaml::{Document, Lines},
};
use crate::{Object, fields};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;

pub(super) fn apply(base: &mut Document, layer: &mut Document) -> Result<()> {
    if let Some(resets) = layer.fields.shift_remove("reset") {
        let lines = layer.lines.take("reset");
        let paths = resets
            .as_array()
            .with_context(|| format!("{}: reset needs a list of field paths", lines.root()))?;
        for (index, path) in paths.iter().enumerate() {
            let at = lines.root().child(&index.to_string());
            let path = path
                .as_str()
                .filter(|p| !p.is_empty())
                .with_context(|| format!("{at}: expected a field path"))?;
            reset(&mut base.fields, &mut base.lines, path)
                .with_context(|| format!("{at}: cannot reset '{path}'"))?;
        }
    }
    if let Some(edit) = layer.fields.get_mut("islands").filter(|v| v.is_object()) {
        let mut lines = layer.lines.take("islands");
        let at = lines.here();
        let previous = base.fields.shift_remove("islands").unwrap_or_default();
        *edit = edit_list(
            previous,
            base.lines.take("islands"),
            edit.take(),
            &mut lines,
            true,
        )
        .with_context(|| format!("{}: islands", at.root()))?;
        layer.lines.children.insert("islands".into(), lines);
    }
    Ok(())
}

fn reset(map: &mut Object, lines: &mut Lines, path: &str) -> Result<()> {
    let Some((key, rest)) = path.split_once('.') else {
        ensure!(map.shift_remove(path).is_some(), "no inherited setting");
        lines.children.remove(path);
        return Ok(());
    };
    let value = map.get_mut(key).context("no inherited setting")?;
    let mut source = lines.take(key);
    if let Some(items) = value.as_array_mut() {
        let (index, field) = island_target(items, rest)?;
        let i = index.to_string();
        let mut item = source.take(&i);
        reset(
            items[index].as_object_mut().context("expected an island")?,
            &mut item,
            field,
        )?;
        source.children.insert(i, item);
    } else {
        reset(
            value.as_object_mut().context("expected a mapping")?,
            &mut source,
            rest,
        )?;
    }
    lines.children.insert(key.into(), source);
    Ok(())
}

fn island_target<'a>(items: &[Value], path: &'a str) -> Result<(usize, &'a str)> {
    let literal = path
        .strip_prefix('"')
        .map(|rest| {
            rest.rsplit_once("\".")
                .context("expected a quoted island ID followed by a field")
        })
        .transpose()?;
    let mut matches = items.iter().enumerate().filter_map(|(index, item)| {
        let id = item.get("id")?.as_str()?;
        let field = match literal {
            Some((name, field)) => (id == name).then_some(field)?,
            None => path.strip_prefix(id)?.strip_prefix('.')?,
        };
        Some((index, field))
    });
    let target = matches
        .next()
        .context("expected an inherited island ID and field")?;
    ensure!(
        matches.next().is_none(),
        "ambiguous island ID, double-quote the ID in the reset path"
    );
    Ok(target)
}

type Item = (Value, Lines);

fn items(value: Value, mut source: Lines) -> Result<Vec<Item>> {
    let Value::Array(list) = value else {
        bail!("expected a list")
    };
    Ok(list
        .into_iter()
        .enumerate()
        .map(|(i, v)| (v, source.take(&i.to_string())))
        .collect())
}

fn index(list: &[Item], name: &str) -> Result<usize> {
    let mut matches = list
        .iter()
        .enumerate()
        .filter(|(_, (item, _))| item.get("id").unwrap_or(item) == name);
    let (i, _) = matches
        .next()
        .with_context(|| format!("no item named '{name}'"))?;
    ensure!(matches.next().is_none(), "ambiguous item '{name}'");
    Ok(i)
}

fn edit_list(
    previous: Value,
    source: Lines,
    edit: Value,
    lines: &mut Lines,
    islands: bool,
) -> Result<Value> {
    let mut list = items(previous, source).context("list edits need an inherited list")?;
    let Value::Object(mut ops) = edit else {
        bail!("expected list edits")
    };
    ensure!(!ops.is_empty(), "empty list edit");
    fields(
        &ops,
        "list edit",
        if islands {
            &["remove", "insert", "append", "update"]
        } else {
            &["remove", "insert", "append"]
        },
    )?;
    if let Some(remove) = ops.shift_remove("remove") {
        for (name, at) in items(remove, lines.take("remove"))? {
            let name = name
                .as_str()
                .with_context(|| format!("{}: remove needs a list of names", at.root()))?;
            let i = index(&list, name).with_context(|| format!("{}: remove", at.root()))?;
            list.remove(i);
        }
    }
    if let Some(insert) = ops.shift_remove("insert") {
        for (spec, mut at) in items(insert, lines.take("insert"))? {
            let Value::Object(mut spec) = spec else {
                bail!("{}: insert needs a list of mappings", at.root())
            };
            fields(&spec, "insert", &["before", "after", "items"])?;
            let (anchor, offset) = match (spec.get("before"), spec.get("after")) {
                (Some(before), None) => (before, 0),
                (None, Some(after)) => (after, 1),
                _ => bail!("{}: insert needs exactly one of before or after", at.root()),
            };
            let i = index(
                &list,
                anchor
                    .as_str()
                    .context("expected a name for before or after")?,
            )
            .with_context(|| format!("{}: insert", at.root()))?;
            let added = items(
                spec.shift_remove("items").context("insert needs items")?,
                at.take("items"),
            )?;
            list.splice(i + offset..i + offset, added);
        }
    }
    if let Some(append) = ops.shift_remove("append") {
        list.extend(items(append, lines.take("append"))?);
    }
    if let Some(update) = ops.shift_remove("update") {
        let mut sources = lines.take("update");
        let Value::Object(changes) = update else {
            bail!("update needs a mapping of island IDs")
        };
        for (id, patch) in changes {
            let mut origin = sources.take(&id);
            let i = index(&list, &id).with_context(|| format!("{}: update", origin.root()))?;
            let (island, location) = &mut list[i];
            let island = island.as_object_mut().context("expected an island")?;
            let Value::Object(mut patch) = patch else {
                bail!("update.{id} needs a mapping")
            };
            ensure!(
                !patch.contains_key("id"),
                "update.{id} cannot rename an island"
            );
            edit_members(island, location, &mut patch, &mut origin)
                .with_context(|| format!("update.{id}"))?;
            overlay(island, location, patch, origin);
        }
    }
    lines.children.clear();
    let mut values = Vec::with_capacity(list.len());
    for (i, (value, source)) in list.into_iter().enumerate() {
        lines.children.insert(i.to_string(), source);
        values.push(value);
    }
    Ok(Value::Array(values))
}

// Only named membership lists support edits. A map of left and right
// activity slots can also replace a flat activity list outright.
fn edit_members(
    base: &mut Object,
    source: &mut Lines,
    patch: &mut Object,
    origin: &mut Lines,
) -> Result<()> {
    for (key, value) in patch {
        if !value.is_object() {
            continue;
        }
        let Some(previous) = base.get_mut(key) else {
            continue;
        };
        let mut lines = origin.take(key);
        let mut old = source.take(key);
        if matches!(key.as_str(), "dynamic" | "activities") && previous.is_object() {
            edit_members(
                previous.as_object_mut().unwrap(),
                &mut old,
                value.as_object_mut().unwrap(),
                &mut lines,
            )?;
        } else if previous.is_array()
            && matches!(
                key.as_str(),
                "widgets" | "activities" | "feedback" | "left" | "right"
            )
            && !(key == "activities"
                && (value.get("left").is_some() || value.get("right").is_some()))
        {
            let at = lines.here();
            *value = edit_list(previous.take(), old, value.take(), &mut lines, false)
                .with_context(|| format!("{}: {key}", at.root()))?;
            origin.children.insert(key.clone(), lines);
            continue;
        }
        source.children.insert(key.clone(), old);
        origin.children.insert(key.clone(), lines);
    }
    Ok(())
}

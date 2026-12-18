use super::{Document, Scope, document::Node, theme};
use crate::{Files, Object, mapping, section};
use anyhow::{Context, Result, ensure};
use serde_json::Value;
use std::collections::HashMap;

pub struct Styles {
    pub theme: Value,
    pub bar: Object,
    surface: Object,
    presets: HashMap<String, Document>,
    defaults: Document,
    groups: HashMap<String, Document>,
}

impl Styles {
    pub fn new(document: &Document, files: &mut Files) -> Result<Self> {
        let data = document.value();
        let lines = document.root();
        let mut styles = Self {
            theme: theme::resolve(
                section(data, "theme", "theme")?,
                lines.child("theme"),
                files,
            )?,
            bar: Object::new(),
            surface: Object::new(),
            presets: HashMap::new(),
            defaults: document.empty(),
            groups: HashMap::new(),
        };
        for (name, settings) in document.section("styles")?.into_fields() {
            ensure!(
                !name.trim().is_empty(),
                "{}: styles needs a nonempty style name",
                settings.root()
            );
            let path = format!("styles.{name}");
            let preset = styles.resolve(settings.into_mapping()?, &path)?;
            styles.presets.insert(name, preset);
        }
        styles.defaults = styles.layer(document.section("defaults")?, "defaults")?;
        styles.bar = styles
            .resolve(document.section("bar")?, "bar")?
            .into_value();
        styles.surface = styles.bar.clone();
        styles.surface.retain(|k, _| {
            matches!(
                k.as_str(),
                "background" | "radius" | "border_color" | "border_width"
            )
        });
        for key in ["clock", "workspaces"] {
            let mut skin = styles.surface.clone();
            skin.extend(section(&styles.bar, key, key)?.clone());
            styles.bar.insert(key.into(), skin.into());
        }
        Ok(styles)
    }

    fn color(&self, node: Node, path: &str) -> Result<Node> {
        if theme::hex(node.value(), true) {
            return Ok(node);
        }
        let at = node.root().at(path);
        let name = node
            .value()
            .as_str()
            .with_context(|| at.error("needs a color"))?;
        let color = self.theme["palette"]
            .get(name)
            .and_then(Value::as_str)
            .with_context(|| format!("{at}: unknown color '{name}'"))?;
        node.replace_text(color)
    }

    fn resolve(&self, source: Document, path: &str) -> Result<Document> {
        source.map_fields(|key, node| {
            let field = format!("{path}.{key}");
            let at = node.root().at(&field);
            match key {
                "labels" => {
                    for (id, label) in mapping(node.value(), &at.to_string())? {
                        let label_at = at.child(id);
                        ensure!(
                            id.parse::<i32>()
                                .is_ok_and(|n| n > 0 && n.to_string() == *id),
                            label_at.error("needs positive workspace numbers")
                        );
                        ensure!(
                            label.as_str().is_some_and(
                                |s| !s.trim().is_empty() && !s.contains(char::is_control)
                            ),
                            label_at.error("needs a single line of text")
                        );
                    }
                    Ok(node)
                }
                "font" => {
                    ensure!(
                        node.value().as_str().is_some_and(|s| !s.trim().is_empty()),
                        at.error("must name a font")
                    );
                    if node.value() == "system" {
                        node.replace_text("monospace")
                    } else {
                        Ok(node)
                    }
                }
                "background" if node.value().is_array() => {
                    node.map_items(|i, stop| self.color(stop, &format!("{field}[{i}]")))
                }
                "background" | "color" | "active_color" | "urgent_color" | "border_color"
                | "shadow_color" | "accent" | "line" | "muted" => self.color(node, &field),
                "states" => node
                    .into_mapping()?
                    .map_fields(|state, settings| {
                        self.resolve(settings.into_mapping()?, &format!("{field}.{state}"))
                            .map(Document::into_node)
                    })
                    .map(Document::into_node),
                "rules" => node.map_items(|i, rule| {
                    self.resolve(rule.into_mapping()?, &format!("{field}[{i}]"))
                        .map(Document::into_node)
                }),
                "set" | "popup" | "clock" | "workspaces" => self
                    .resolve(node.into_mapping()?, &field)
                    .map(Document::into_node),
                _ => Ok(node),
            }
        })
    }

    fn layer(&self, mut settings: Document, path: &str) -> Result<Document> {
        let preset = settings.take("style");
        let direct = self.resolve(settings, path)?;
        let Some(preset) = preset else {
            return Ok(direct);
        };
        let mut result = preset
            .value()
            .as_str()
            .and_then(|name| self.presets.get(name))
            .with_context(|| {
                preset
                    .root()
                    .at(format!("{path}.style"))
                    .error(format!("unknown style {}", preset.value()))
            })?
            .clone();
        result.overlay(direct);
        Ok(result)
    }

    pub fn island(&mut self, entry: &Document, path: &str, names: &[String]) -> Result<Object> {
        let defaults = self.layer(entry.section("defaults")?, &format!("{path}.defaults"))?;
        for name in names {
            self.groups.insert(name.clone(), defaults.clone());
        }
        let mut surface = self.surface.clone();
        let mut direct = entry.clone();
        direct.retain(|k| Scope::Island.allows(k));
        surface.extend(self.resolve(direct, path)?.into_value());
        Ok(surface)
    }

    pub fn widget(
        &self,
        name: &str,
        definition: &Document,
        overrides: &Document,
    ) -> Result<Document> {
        let extract = |settings: &Document, path: &str| {
            let mut layer = settings.clone();
            layer.retain(|key| Scope::Widget.allows(key) || key == "style");
            if let Some(popup) = layer.take("popup") {
                let mut popup = popup.into_mapping()?;
                popup.retain(|key| Scope::Popup.allows(key));
                layer.insert("popup", popup.into_node());
            }
            self.layer(layer, path)
        };
        let mut result = extract(definition, name)?;
        result.overlay(self.defaults.clone());
        if let Some(group) = self.groups.get(name) {
            result.overlay(group.clone());
        }
        result.overlay(extract(overrides, &format!("widgets.{name}"))?);
        Ok(result)
    }
}

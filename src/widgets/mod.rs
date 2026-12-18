mod controls;
mod icons;

use crate::{
    Files, Object, assets,
    config::{Configuration, Field, Layout, Site, read, schema::DEFINITION},
    section,
};
use anyhow::{Context, Result, bail, ensure};
use controls::Source;
pub(crate) use controls::sources;
use serde::Serialize;
use serde_json::Value;
use std::{
    collections::{BTreeMap, BTreeSet},
    fs,
    path::{Path, PathBuf},
};

#[derive(Serialize)]
pub struct Widget {
    pub id: String,
    source: Source,
    #[serde(flatten)]
    settings: Object,
}

// Only placed widgets trigger other popups. Keep the referencing gesture's
// location until we have checked the target, then drop it before publication.
struct Resolved {
    path: PathBuf,
    widget: Widget,
    targets: BTreeMap<String, Site>,
}

fn popup_targets(settings: &Object, origin: &Field) -> BTreeMap<String, Site> {
    let mut targets = BTreeMap::new();
    if let Some(bindings) = settings.get("interactions").and_then(Value::as_object) {
        for (gesture, binding) in bindings {
            if let Some(id) = binding.as_str().and_then(|s| s.strip_prefix("popup:")) {
                targets
                    .entry(id.to_owned())
                    .or_insert_with(|| origin.child("interactions").child(gesture).site());
            }
        }
    }
    targets
}

#[derive(Serialize)]
pub struct Entry {
    pub id: String,
    pub placed: bool,
    pub activity: bool,
    #[serde(flatten)]
    pub definition: Definition,
}

#[derive(Serialize)]
#[serde(untagged)]
pub enum Definition {
    Resolved { path: PathBuf, settings: Widget },
    Invalid { error: String },
}

pub fn entries(path: &Path, defaults: &Path, profile: Option<&str>) -> Result<Vec<Entry>> {
    Ok(Catalog::open(path, defaults, &mut Files::new(), profile)?.describe())
}

pub fn valid_widget_id(name: &str) -> bool {
    !name.is_empty()
        && name
            .bytes()
            .enumerate()
            .all(|(i, b)| b.is_ascii_lowercase() || b.is_ascii_digit() || i > 0 && b == b'-')
}

pub(crate) struct Catalog {
    directories: [PathBuf; 2],
    layout: Layout,
}

impl Catalog {
    pub fn open(
        path: &Path,
        defaults: &Path,
        files: &mut Files,
        profile: Option<&str>,
    ) -> Result<Self> {
        Ok(Self {
            directories: [path.with_file_name("widgets"), defaults.join("widgets")],
            layout: Layout::read(path, files, profile)?,
        })
    }

    fn definition(&self, name: &str, files: &mut Files) -> Result<PathBuf> {
        ensure!(valid_widget_id(name), "invalid widget ID '{name}'");
        for dir in &self.directories {
            let path = dir.join(format!("{name}.yaml"));
            files.insert(path.clone());
            if path.is_file() {
                return Ok(path);
            }
        }
        bail!("{name}: no definition at widgets/{name}.yaml")
    }

    fn resolve(&self, name: &str, files: &mut Files) -> Result<Resolved> {
        let path = self.definition(name, files)?;
        let definition = read(&path)?;
        DEFINITION.check(&definition, name)?;
        let overrides = self.layout.overrides.section(name)?;
        let mut appearance = self.layout.styles.widget(name, &definition, &overrides)?;
        let choices = icons::resolve(name, [&overrides, &definition], files)?;

        let mut effective = definition;
        effective.apply_overrides(overrides);
        // A shared popup style must never create a popup on its own.
        let implicit_style = if effective.value().contains_key("popup") {
            None
        } else {
            appearance.take("popup")
        };
        effective.overlay(appearance);
        let origin = effective.root().at(name).widget(&path);
        let mut settings = effective.value().clone();
        let source = controls::resolve(&origin, &mut settings)?;
        if let Some(Value::Object(panel)) = settings.get_mut("popup")
            && let Some(style) = implicit_style
        {
            panel.extend(style.into_mapping()?.into_value());
        }
        let mut widget = Widget {
            id: name.into(),
            source,
            settings,
        };
        if !choices.is_empty() {
            widget.settings.insert("icons".into(), choices.into());
        }
        for key in ["popup", "activity"] {
            let Some(section) = widget.settings.get_mut(key) else {
                continue;
            };
            let Some(qml) = section["qml"].as_str() else {
                continue;
            };
            let field = origin.child(key).child("qml");
            let component = field
                .location
                .file
                .with_file_name(qml)
                .components()
                .collect::<PathBuf>();
            section["qml"] = assets::versioned_url(&component, files)
                .with_context(|| format!("{field}: missing {key} {}", component.display()))?
                .into();
        }
        let targets = popup_targets(&widget.settings, &origin);
        Ok(Resolved {
            path,
            widget,
            targets,
        })
    }

    fn describe(&self) -> Vec<Entry> {
        let mut names: BTreeSet<_> = self.layout.activities.keys().cloned().collect();
        for dir in &self.directories {
            for entry in fs::read_dir(dir).into_iter().flatten().flatten() {
                if let Some(filename) = entry.file_name().to_str()
                    && !filename.starts_with('.')
                    && let Some(id) = filename.strip_suffix(".yaml")
                {
                    names.insert(id.to_owned());
                }
            }
        }
        let placed = &self.layout.names;
        for id in placed {
            names.remove(id);
        }
        placed
            .iter()
            .chain(&names)
            .enumerate()
            .map(|(index, id)| {
                let definition = match self.resolve(id, &mut Files::new()) {
                    Ok(found) => Definition::Resolved {
                        path: found.path,
                        settings: found.widget,
                    },
                    Err(e) => Definition::Invalid {
                        error: format!("{e:#}"),
                    },
                };
                Entry {
                    id: id.clone(),
                    placed: index < placed.len(),
                    activity: self.layout.activities.contains_key(id),
                    definition,
                }
            })
            .collect()
    }

    pub(crate) fn load(mut self, files: &mut Files) -> Result<Configuration> {
        let mut targets = BTreeMap::new();
        let mut widgets = Vec::new();
        for id in &self.layout.names {
            let found = self.resolve(id, files)?;
            targets.extend(found.targets);
            widgets.push(found.widget);
        }
        let mut auxiliary = vec![];
        let mut settings = section(&self.layout.styles.bar, "clock", "bar.clock")?.clone();
        let visible = settings.get("visible") != Some(&Value::Bool(false));
        settings.retain(|key, _| {
            !matches!(
                key.as_str(),
                "background" | "border_color" | "border_width" | "radius" | "visible"
            )
        });
        settings.insert("source".into(), "clock".into());
        let clock = self.layout.clock.root().at("bar.clock");
        let source = controls::resolve(&clock, &mut settings)?;
        if visible {
            // Only replace a clock that the layout added implicitly.
            if !self.layout.clock_placed && widgets.iter().any(|w| w.source == Source::Clock) {
                self.layout
                    .islands
                    .retain(|island| island["id"] != "bar.clock");
            } else {
                targets.extend(popup_targets(&settings, &clock));
                auxiliary.push(Widget {
                    id: "bar.clock".into(),
                    source,
                    settings,
                });
            }
        }

        // A bar button, a popup shortcut and an activity share one provider by ID.
        for id in targets
            .keys()
            .chain(self.layout.activities.keys())
            .collect::<BTreeSet<_>>()
        {
            if !widgets.iter().chain(&auxiliary).any(|w| w.id == *id) {
                let found = self.resolve(id, files).map_err(|error| {
                    match self.layout.activities.get(id) {
                        Some(site) => error.context(site.error(format!("activity '{id}'"))),
                        None => error.context(targets[id].error(format!("popup target '{id}'"))),
                    }
                })?;
                auxiliary.push(found.widget);
            }
        }
        for widget in widgets.iter().chain(&auxiliary) {
            let id = &widget.id;
            if let Some(site) = self.layout.activities.get(id) {
                ensure!(
                    matches!(
                        widget.source,
                        Source::Media | Source::Timer | Source::Stopwatch
                    ) || widget.settings.contains_key("activity"),
                    site.error(format!("dynamic activity '{id}' needs media, timer, stopwatch or a custom activity definition"))
                );
            }
            if let Some(site) = targets.get(id) {
                ensure!(
                    widget.settings.contains_key("popup"),
                    site.error(format!("{id} has no popup"))
                );
            }
        }
        ensure!(
            widgets
                .iter()
                .chain(&auxiliary)
                .filter(|w| w.source == Source::Audio)
                .count()
                <= 1,
            "only one audio control is supported"
        );
        let layout = self.layout;
        for (id, site) in &layout.feedback {
            ensure!(
                widgets.iter().any(|w| w.id == *id
                    && matches!(w.source, Source::Audio | Source::Brightness | Source::NightLight)),
                site.error(format!("dynamic feedback {id} must reference a placed audio, brightness or night-light widget"))
            );
        }
        Ok(Configuration {
            profile: layout.profile,
            theme: layout.styles.theme,
            bar: layout.styles.bar,
            islands: layout.islands,
            auxiliary,
            widgets,
            trackpad_speed: layout.trackpad_speed,
            reduced: layout.reduced,
        })
    }
}

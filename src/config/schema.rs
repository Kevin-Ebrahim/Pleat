// Field descriptions are shared by the YAML reader and editor export.
// Checks that depend on a provider, a theme or other widgets run after resolution.
use super::yaml::Location;
use crate::Object as Map;
use anyhow::{Result, bail, ensure};
use serde_json::{Value, json};

#[derive(Clone, Copy, PartialEq)]
pub enum Scope {
    Bar,
    Clock,
    Workspaces,
    Island,
    Widget,
    Control,
    Popup,
    Paint,
}

#[derive(Clone, Copy)]
enum Kind {
    Text,
    Flag,
    Integer(i32, i32),
    Number(i32, i32),
    Positive,
    Choices(&'static [&'static str]),
    Strings,
    Command,
    TextMap,
    Background,
    Activities,
    Conditions,
    Source,
    Overrides,
    Object(Section),
    Named(Section),
    List(Section),
}

use Kind::*;
use Scope::*;
type Fields = &'static [(&'static str, Kind)];

#[derive(Clone, Copy)]
pub(crate) struct Section(Fields, Option<Scope>);

const INTERACTIONS: Section = Section(
    &[
        ("left", Text),
        ("right", Text),
        ("middle", Text),
        ("scroll", Choices(&["adjust", "none"])),
    ],
    None,
);
const PAINT: Kind = Object(Section(&[], Some(Paint)));
const STATES: Section = Section(
    &[
        ("active", PAINT),
        ("open", PAINT),
        ("hover", PAINT),
        ("pressed", PAINT),
        ("failed", PAINT),
    ],
    None,
);
const RULE: Section = Section(&[("when", Conditions), ("set", PAINT)], None);

const SURFACE: Fields = &[
    ("background", Background),
    ("radius", Integer(0, 64)),
    ("border_color", Text),
    ("border_width", Integer(0, 6)),
];
const TYPOGRAPHY: Fields = &[
    ("font", Text),
    ("font_size", Integer(9, 22)),
    ("font_weight", Integer(1, 1000)),
    ("letter_spacing", Number(-1, 8)),
    ("color", Text),
    ("padding", Integer(0, 48)),
];

impl Scope {
    fn fields(self) -> impl Iterator<Item = (&'static str, Kind)> {
        let typography = if matches!(self, Clock | Workspaces | Widget | Control) {
            TYPOGRAPHY
        } else {
            &[]
        };
        let extra: Fields = match self {
            Bar => &[
                ("height", Integer(34, 64)),
                ("gap", Integer(0, 48)),
                ("edge", Integer(0, 128)),
                ("top", Integer(0, 128)),
                ("clock", Object(Section(&[], Some(Clock)))),
                ("workspaces", Object(Section(&[], Some(Workspaces)))),
            ],
            Clock => &[
                ("visible", Flag),
                ("format", Text),
                ("date_format", Text),
                ("interactions", Object(INTERACTIONS)),
                ("popup", Object(Section(&[], Some(Popup)))),
            ],
            Workspaces => &[
                ("visible", Flag),
                ("gap", Integer(0, 48)),
                ("count", Integer(1, 30)),
                ("active_color", Text),
                (
                    "indicator",
                    Choices(&[
                        "numbers",
                        "dots",
                        "bars",
                        "pills",
                        "frame",
                        "underline",
                        "aurora",
                        "kanji",
                        "roman",
                        "custom",
                    ]),
                ),
                ("visibility", Choices(&["fixed", "occupied", "dynamic"])),
                ("preview", Choices(&["windows", "none"])),
                ("scroll", Flag),
                ("show_occupancy", Flag),
                ("labels", TextMap),
                ("trackpad_speed", Positive),
                ("urgent_color", Text),
            ],
            Island => &[("gap", Integer(0, 48)), ("padding", Integer(0, 48))],
            Widget | Control => &[
                ("active_color", Text),
                ("gap", Integer(0, 48)),
                ("size", Integer(10, 28)),
                ("opacity", Number(0, 1)),
                ("show_label", Flag),
                ("states", Object(STATES)),
                ("rules", List(RULE)),
            ],
            Popup => &[
                ("font", Text),
                ("color", Text),
                ("accent", Text),
                ("muted", Text),
                ("line", Text),
                ("shadow_color", Text),
                ("shadow_blur", Integer(0, 48)),
                ("shadow_offset", Integer(-16, 16)),
                ("height", Integer(120, 900)),
                ("width", Integer(240, 800)),
                ("duration", Integer(0, 1000)),
            ],
            Paint => &[("color", Text), ("opacity", Number(0, 1))],
        };
        let panel: Fields = match self {
            Widget => &[("popup", Object(Section(&[], Some(Popup))))],
            Control => &[("popup", Object(Section(&[("qml", Text)], Some(Popup))))],
            _ => &[],
        };
        let controls = if self == Control { WIDGET_FIELDS } else { &[] };
        SURFACE
            .iter()
            .chain(typography)
            .chain(extra)
            .chain(panel)
            .chain(controls)
            .copied()
    }

    pub fn allows(self, key: &str) -> bool {
        self.fields().any(|(k, _)| k == key)
    }
}

const SLIDER: Section = Section(
    &[
        ("field", Text),
        ("label", Text),
        ("unit", Text),
        ("min", Integer(-i32::MAX, i32::MAX)),
        ("max", Integer(-i32::MAX, i32::MAX)),
        ("step", Integer(1, i32::MAX)),
        ("reverse_scroll", Flag),
        ("set", Command),
        ("colors", Strings),
        ("low_label", Text),
        ("high_label", Text),
    ],
    None,
);
const SELECTION: Section = Section(
    &[
        ("field", Text),
        ("label", Text),
        ("options", TextMap),
        ("set", Command),
    ],
    None,
);
const ACTIVITY: Section = Section(
    &[
        ("field", Text),
        ("unit", Text),
        ("shortcut", Text),
        ("completion", Text),
        ("qml", Text),
    ],
    None,
);
const SWIPE: Kind = Choices(&["remove", "play_next", "play_last", "none"]);
const QUEUE: Section = Section(&[("swipe_left", SWIPE), ("swipe_right", SWIPE)], None);
const WIDGET_FIELDS: Fields = &[
    ("style", Text),
    ("label", Text),
    ("icon", Text),
    ("active_icon", Text),
    ("fallback", Text),
    ("status", Command),
    ("action", Command),
    ("interval", Integer(1, 86400)),
    ("interactions", Object(INTERACTIONS)),
    ("slider", Object(SLIDER)),
    ("selection", Object(SELECTION)),
    ("activity", Object(ACTIVITY)),
    ("display_device", Text),
    ("keyboard_device", Text),
    ("trackpad_speed", Positive),
    ("format", Text),
    ("date_format", Text),
    ("week_start", Choices(&["monday", "sunday"])),
    ("cities", Strings),
    ("queue", Object(QUEUE)),
];

pub(crate) const OVERRIDE: Section = Section(&[], Some(Control));
pub(crate) const DEFINITION: Section = Section(&[("source", Source)], Some(Control));

const THEME: Section = Section(
    &[
        ("source", Choices(&["omarchy", "custom"])),
        ("font", Text),
        ("icons", Choices(&["system"])),
        ("palette", TextMap),
        ("paper", Text),
        ("ink", Text),
        ("muted", Text),
        ("line", Text),
        ("accent", Text),
    ],
    None,
);
const DYNAMIC: Section = Section(
    &[
        ("mode", Choices(&["compact"])),
        ("appearance", Choices(&["joined"])),
        ("activities", Activities),
        ("feedback", Strings),
        ("feedback_ms", Integer(1, 60000)),
        ("completion_ms", Integer(0, 60000)),
    ],
    None,
);
const DEFAULTS: Section = Section(&[("style", Text)], Some(Widget));
const ISLAND: Section = Section(
    &[
        ("id", Text),
        ("position", Choices(&["left", "center", "right"])),
        ("shape", Choices(&["capsule", "notch"])),
        ("widgets", Strings),
        ("dynamic", Object(DYNAMIC)),
        ("defaults", Object(DEFAULTS)),
    ],
    Some(Island),
);

pub(super) const LAYOUT: Section = Section(
    &[
        ("theme", Object(THEME)),
        ("styles", Named(Section(&[], Some(Widget)))),
        ("bar", Object(Section(&[], Some(Bar)))),
        ("islands", List(ISLAND)),
        ("defaults", Object(DEFAULTS)),
        ("widgets", Overrides),
        ("reduced_motion", Flag),
        ("trackpad_speed", Positive),
    ],
    None,
);

impl Section {
    fn fields(self) -> impl Iterator<Item = (&'static str, Kind)> {
        self.0
            .iter()
            .copied()
            .chain(self.1.into_iter().flat_map(Scope::fields))
    }

    pub(crate) fn check(self, fields: &Map, lines: Location<'_>, path: &str) -> Result<()> {
        for (key, value) in fields {
            let child = lines.child(key);
            let Some((_, kind)) = self.fields().find(|(k, _)| k == key) else {
                if path.is_empty() {
                    bail!("{child}: unknown option '{key}'");
                }
                bail!("{child}: {path}: unknown option '{key}'");
            };
            let at = if path.is_empty() {
                key.clone()
            } else {
                format!("{path}.{key}")
            };
            let location = || format!("{child}: {at}");
            match kind {
                Flag => ensure!(value.is_boolean(), "{} must be true or false", location()),
                Text => ensure!(value.is_string(), "{} must be text", location()),
                Integer(low, high) | Number(low, high) => {
                    if key == "step" {
                        ensure!(
                            value.as_i64().is_some_and(|n| n > 0),
                            "{} needs a positive step",
                            location()
                        );
                    }
                    ensure!(
                        (matches!(kind, Number(..)) || value.is_i64())
                            && value
                                .as_f64()
                                .is_some_and(|n| (low as f64..=high as f64).contains(&n)),
                        "{} must be {low}–{high}",
                        location()
                    );
                }
                Positive => ensure!(
                    value.as_f64().is_some_and(|v| v > 0.0),
                    "{} must be a positive number",
                    location()
                ),
                Choices(names) => ensure!(
                    value.as_str().is_some_and(|v| names.contains(&v)),
                    "{} must be {}",
                    location(),
                    names.join(", ")
                ),
                Object(section) => {
                    let Some(obj) = value.as_object() else {
                        bail!("{} must be a mapping", location())
                    };
                    section.check(obj, child, &at)?;
                }
                Named(section) => {
                    let Some(map) = value.as_object() else {
                        bail!("{} must be a mapping", location())
                    };
                    for (name, entry) in map {
                        let pos = child.child(name);
                        let Some(obj) = entry.as_object() else {
                            bail!("{pos}: {at}.{name} must be a mapping")
                        };
                        section.check(obj, pos, &format!("{at}.{name}"))?;
                    }
                }
                List(section) => {
                    let Some(list) = value.as_array() else {
                        bail!("{} must be a list", location())
                    };
                    for (i, entry) in list.iter().enumerate() {
                        let pos = child.child(&i.to_string());
                        let Some(obj) = entry.as_object() else {
                            bail!("{pos}: {at}[{i}] must be a mapping")
                        };
                        section.check(obj, pos, &format!("{at}[{i}]"))?;
                    }
                }
                TextMap => ensure!(
                    value
                        .as_object()
                        .is_some_and(|m| m.values().all(Value::is_string)),
                    "{} must map text keys to text values",
                    location()
                ),
                Strings => ensure!(
                    value
                        .as_array()
                        .is_some_and(|a| a.iter().all(Value::is_string)),
                    "{} must be a list of strings",
                    location()
                ),
                Command => ensure!(
                    value.as_array().is_some_and(|a| !a.is_empty()
                        && a.iter().all(|v| v
                            .as_str()
                            .is_some_and(|s| !s.is_empty() && !s.contains('\0')))),
                    "{} must be a list of command arguments",
                    location()
                ),
                // Overrides are checked when the widget is resolved. These
                // fields have specialised checks in the corresponding resolver.
                Overrides | Background | Activities | Conditions | Source => {}
            }
        }
        Ok(())
    }

    fn schema(self) -> Value {
        let properties = self
            .fields()
            .map(|(key, kind)| (key.to_owned(), kind.schema()))
            .collect::<Map>();
        json!({"type":"object","properties":properties,"additionalProperties":false})
    }
}

impl Kind {
    fn schema(self) -> Value {
        match self {
            Text => json!({"type":"string"}),
            Flag => json!({"type":"boolean"}),
            Integer(min, max) => json!({"type":"integer","minimum":min,"maximum":max}),
            Number(min, max) => json!({"type":"number","minimum":min,"maximum":max}),
            Positive => json!({"type":"number","exclusiveMinimum":0}),
            Choices(names) => json!({"enum":names}),
            Source => json!({"enum":crate::widgets::sources()}),
            Strings => json!({"type":"array","items":Text.schema()}),
            Command => json!({"type":"array","minItems":1,"items":{"type":"string","minLength":1}}),
            TextMap => json!({"type":"object","additionalProperties":Text.schema()}),
            Background => {
                json!({"oneOf":[Text.schema(),{"type":"array","items":Text.schema(),"minItems":2,"maxItems":2}]})
            }
            Conditions => json!({"type":"object","minProperties":1}),
            Activities => {
                json!({"oneOf":[Strings.schema(),{"type":"object","properties":{"left":Strings.schema(),"right":Strings.schema()},"additionalProperties":false}]})
            }
            Object(section) => section.schema(),
            Named(section) => json!({"type":"object","additionalProperties":section.schema()}),
            List(section) => json!({"type":"array","items":section.schema()}),
            Overrides => Named(OVERRIDE).schema(),
        }
    }
}

pub fn layout_schema() -> Value {
    let mut schema = fragment_schema();
    schema["title"] = json!("Pleat layout");
    let name = json!({"pattern":"^[a-z0-9][a-z0-9-]*$", "not":{"const":"base"}});
    schema["properties"]["profiles"] = json!({
        "description":"Named layout fragments to apply after the main layout.",
        "type":"object", "propertyNames":name,
        "additionalProperties":{"type":"string","minLength":1}
    });
    schema["properties"]["machines"] = json!({
        "description":"Select a declared profile by exact hostname.",
        "type":"object", "propertyNames":{"minLength":1},
        "additionalProperties":{"type":"string","allOf":[name]}
    });
    schema["anyOf"] = json!([{"required":["islands"]},{"required":["imports"]}]);
    schema
}

fn list_edits(items: Value) -> Value {
    json!({
        "type":"object", "minProperties":1, "additionalProperties":false,
        "properties":{
            "remove": Strings.schema(),
            "insert":{"type":"array", "items":{
                "type":"object", "additionalProperties":false, "required":["items"],
                "properties":{"before":Text.schema(),"after":Text.schema(),"items":items},
                "oneOf":[{"required":["before"]},{"required":["after"]}]
            }},
            "append":items
        }
    })
}

pub fn fragment_schema() -> Value {
    let mut schema = LAYOUT.schema();
    schema["$schema"] = json!("http://json-schema.org/draft-07/schema#");
    schema["title"] = json!("Pleat layout fragment");
    schema["properties"]["imports"] = json!({"type":"array","items":{"type":"string","minLength":1},
        "description":"Read these layout files in order before applying this file."});
    schema["properties"]["reset"] = json!({"type":"array","items":{"type":"string","minLength":1},
        "description":"Discard inherited fields by path before applying this file."});

    let mut island = schema["properties"]["islands"]["items"].take();
    island["properties"]["widgets"]["minItems"] = json!(1);
    island["properties"]["widgets"]["uniqueItems"] = json!(true);
    let mut update = island.clone();
    island["required"] = json!(["widgets"]);
    island["properties"]["dynamic"]["required"] = json!(["activities"]);

    let fields = &mut update["properties"];
    fields.as_object_mut().unwrap().remove("id");
    let names = json!({"oneOf":[Strings.schema(),{"$ref":"#/definitions/listEdits"}]});
    fields["widgets"] = names.clone();
    let dynamic = &mut fields["dynamic"]["properties"];
    dynamic["feedback"] = names.clone();
    let sides = &mut dynamic["activities"]["oneOf"][1]["properties"];
    sides["left"] = names.clone();
    sides["right"] = names;
    dynamic["activities"]["oneOf"]
        .as_array_mut()
        .unwrap()
        .push(json!({"$ref":"#/definitions/listEdits"}));

    let islands = json!({"type":"array","items":{"$ref":"#/definitions/island"}});
    let mut edits = list_edits(islands.clone());
    edits["properties"]["update"] = json!({"type":"object","additionalProperties":update,
        "description":"Change inherited islands by their explicit IDs."});
    schema["definitions"] = json!({"island":island,"listEdits":list_edits(Strings.schema())});
    schema["properties"]["islands"] = json!({"oneOf":[islands,edits]});
    schema
}

pub fn widget_schema() -> Value {
    let mut schema = DEFINITION.schema();
    schema["$schema"] = json!("http://json-schema.org/draft-07/schema#");
    schema["title"] = json!("Pleat widget");
    schema
}

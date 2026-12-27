// All supplied fields share one description across the CLI and the editor.
mod export;
pub(crate) mod settings;
mod validate;
pub use export::{fragment_schema, layout_schema, widget_schema};

#[derive(Clone, Copy, PartialEq)]
enum Form {
    Complete,
    Fragment,
    // Update syntax is consumed by the edit parser before validation.
    Update,
}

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
    Nonblank,
    WidgetId,
    SettingDeclarations,
    SettingValues,
    Flag,
    Integer(i32, i32),
    Number(i32, i32),
    Positive,
    Choices(&'static [&'static str]),
    Strings,
    Metrics,
    Command,
    TextMap,
    Background,
    Activities,
    Members(Membership),
    Islands(Section),
    Conditions,
    Source,
    Object(Section),
    Nonempty(Section),
    Named(Section),
    List(Section),
}

use Kind::*;
use Scope::*;
type Fields = &'static [(&'static str, Kind)];

#[derive(Clone, Copy)]
pub(crate) struct Section {
    fields: Fields,
    scope: Option<Scope>,
    required: &'static [&'static str],
}

const fn section(fields: Fields, scope: Option<Scope>) -> Section {
    Section {
        fields,
        scope,
        required: &[],
    }
}

impl Section {
    const fn requiring(mut self, required: &'static [&'static str]) -> Self {
        self.required = required;
        self
    }

    fn required_fields(self, form: Form) -> &'static [&'static str] {
        match form {
            Form::Complete => self.required,
            Form::Fragment | Form::Update => &[],
        }
    }
}

#[derive(Clone, Copy)]
pub(super) struct Membership {
    label: &'static str,
    nonempty: bool,
}

const WIDGETS: Membership = Membership {
    label: "widget",
    nonempty: true,
};
pub(super) const ADDITIONS: Membership = Membership {
    label: "widget ID",
    nonempty: false,
};
const ACTIVITIES: Membership = Membership {
    label: "activity",
    nonempty: true,
};
const SIDE: Membership = Membership {
    label: "activity",
    nonempty: false,
};
const FEEDBACK: Membership = Membership {
    label: "feedback",
    nonempty: false,
};
const SIDES: Section = section(&[("left", Members(SIDE)), ("right", Members(SIDE))], None);

pub(super) enum EditTarget {
    List,
    Nested(Section),
}

impl Section {
    // A split activity mapping is a replacement or partial update. Other
    // mappings in a membership field describe operations on the list.
    pub(super) fn edit_target(self, key: &str, patch: &crate::Object) -> Option<EditTarget> {
        let (_, kind) = self.fields().find(|(name, _)| *name == key)?;
        match kind {
            Activities
                if patch.is_empty() || SIDES.fields().any(|(k, _)| patch.contains_key(k)) =>
            {
                Some(EditTarget::Nested(SIDES))
            }
            Members(_) | Activities => Some(EditTarget::List),
            Object(child)
                if child
                    .fields()
                    .any(|(_, k)| matches!(k, Members(_) | Activities)) =>
            {
                Some(EditTarget::Nested(child))
            }
            _ => None,
        }
    }
}

const INTERACTIONS: Section = section(
    &[
        ("left", Text),
        ("right", Text),
        ("middle", Text),
        ("scroll", Choices(&["adjust", "none"])),
    ],
    None,
);
const CLOCK: Kind = Object(section(&[], Some(Clock)));
const WORKSPACES: Kind = Object(section(&[], Some(Workspaces)));
const PANEL: Kind = Object(section(&[], Some(Popup)));
const CONTROL_PANEL: Kind = Object(section(&[("qml", Text)], Some(Popup)));
const PAINT_FIELDS: Section = section(&[], Some(Paint));
const PAINT: Kind = Object(PAINT_FIELDS);
const COMPARISONS: &[&str] = &["lt", "lte", "gt", "gte"];
const STATES: Section = section(
    &[
        ("active", PAINT),
        ("open", PAINT),
        ("hover", PAINT),
        ("pressed", PAINT),
        ("failed", PAINT),
    ],
    None,
);
const RULE: Section = section(
    &[("when", Conditions), ("set", Nonempty(PAINT_FIELDS))],
    None,
)
.requiring(&["when", "set"]);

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
                ("clock", CLOCK),
                ("workspaces", WORKSPACES),
            ],
            Clock => &[
                ("visible", Flag),
                ("format", Text),
                ("date_format", Text),
                ("interactions", Object(INTERACTIONS)),
                ("popup", PANEL),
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
            Widget => &[("popup", PANEL)],
            Control => &[("popup", CONTROL_PANEL)],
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

const SLIDER: Section = section(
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
const SELECTION: Section = section(
    &[
        ("field", Text),
        ("label", Text),
        ("options", TextMap),
        ("set", Command),
    ],
    None,
);
const ACTIVITY: Section = section(
    &[
        ("field", Text),
        ("unit", Text),
        ("shortcut", Text),
        ("completion", Text),
        ("qml", Text),
    ],
    None,
);
const LOCATION: Section = section(
    &[
        ("latitude", Number(-90, 90)),
        ("longitude", Number(-180, 180)),
    ],
    None,
)
.requiring(&["latitude", "longitude"]);
const SWIPE: Kind = Choices(&["remove", "play_next", "play_last", "none"]);
const QUEUE: Section = section(&[("swipe_left", SWIPE), ("swipe_right", SWIPE)], None);
const METRICS: &[&str] = &["cpu", "ram", "gpu"];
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
    ("location", Object(LOCATION)),
    ("metrics", Metrics),
    ("monitor", Command),
    ("queue", Object(QUEUE)),
];

const METADATA: Section = section(
    &[
        ("name", Nonblank),
        ("description", Nonblank),
        ("author", Nonblank),
        ("version", Nonblank),
        ("license", Nonblank),
        ("homepage", Nonblank),
    ],
    None,
)
.requiring(&["name"]);

const OVERRIDE: Section = section(
    &[("use", WidgetId), ("settings", SettingValues)],
    Some(Control),
);
pub(crate) const DEFINITION: Section = section(
    &[
        ("source", Source),
        ("metadata", Object(METADATA)),
        ("settings", SettingDeclarations),
    ],
    Some(Control),
);

const THEME: Section = section(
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
const DYNAMIC: Section = section(
    &[
        ("mode", Choices(&["compact"])),
        ("appearance", Choices(&["joined"])),
        ("neighbors", Choices(&["fixed", "push"])),
        ("activities", Activities),
        ("feedback", Members(FEEDBACK)),
        ("feedback_ms", Integer(1, 60000)),
        ("completion_ms", Integer(0, 60000)),
    ],
    None,
)
.requiring(&["activities"]);
const DEFAULTS: Section = section(&[("style", Text)], Some(Widget));
pub(super) const ISLAND: Section = section(
    &[
        ("id", Text),
        ("position", Choices(&["left", "center", "right"])),
        ("shape", Choices(&["capsule", "notch"])),
        ("widgets", Members(WIDGETS)),
        ("dynamic", Object(DYNAMIC)),
        ("defaults", Object(DEFAULTS)),
    ],
    Some(Island),
)
.requiring(&["widgets"]);

pub(super) const LAYOUT: Section = section(
    &[
        ("theme", Object(THEME)),
        ("styles", Named(section(&[], Some(Widget)))),
        ("bar", Object(section(&[], Some(Bar)))),
        ("islands", Islands(ISLAND)),
        ("defaults", Object(DEFAULTS)),
        ("widgets", Named(OVERRIDE)),
        ("reduced_motion", Flag),
        ("trackpad_speed", Positive),
    ],
    None,
);

impl Section {
    fn fields(self) -> impl Iterator<Item = (&'static str, Kind)> {
        self.fields
            .iter()
            .copied()
            .chain(self.scope.into_iter().flat_map(Scope::fields))
    }
}

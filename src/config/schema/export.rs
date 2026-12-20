use super::*;
use crate::Object as Map;
use serde_json::{Value, json};

impl Section {
    fn schema(self, form: Form) -> Value {
        let properties = self
            .fields()
            .filter(|(key, _)| {
                !(form == Form::Update && self.scope == Some(Island) && *key == "id")
            })
            .map(|(key, kind)| (key.to_owned(), kind.schema(form)))
            .collect::<Map>();
        let mut schema =
            json!({"type":"object","properties":properties,"additionalProperties":false});
        let required = self.required_fields(form);
        if !required.is_empty() {
            schema["required"] = json!(required);
        }
        schema
    }
}

impl Membership {
    fn schema(self, form: Form) -> Value {
        let names = json!({"type":"array", "minItems":usize::from(self.nonempty),
            "items":{"type":"string","pattern":r"\S"}, "uniqueItems":true});
        match form {
            Form::Complete | Form::Fragment => names,
            Form::Update => json!({"oneOf":[names, edits_ref()]}),
        }
    }
}

fn edits_ref() -> Value {
    json!({"$ref":"#/definitions/listEdits"})
}

fn activities(form: Form) -> Value {
    let mut sides = SIDES.schema(form);
    if form != Form::Update {
        sides["anyOf"] = SIDES
            .fields()
            .map(|(side, _)| json!({"required":[side], "properties":{(side):{"minItems":1}}}))
            .collect();
    }
    let mut alternatives = vec![ACTIVITIES.schema(Form::Complete), sides];
    if form == Form::Update {
        alternatives.push(edits_ref());
    }
    json!({"oneOf": alternatives})
}

impl Kind {
    fn schema(self, form: Form) -> Value {
        match self {
            SettingDeclarations => settings::schema(true),
            SettingValues => settings::schema(false),
            Nonblank => json!({"type":"string","pattern":r"\S"}),
            WidgetId => json!({"type":"string","pattern":"^[a-z0-9][a-z0-9-]*$",
                "description":"Use this widget definition with the current instance ID."}),
            Text => json!({"type":"string"}),
            Flag => json!({"type":"boolean"}),
            Integer(min, max) => json!({"type":"integer","minimum":min,"maximum":max}),
            Number(min, max) => json!({"type":"number","minimum":min,"maximum":max}),
            Positive => json!({"type":"number","exclusiveMinimum":0}),
            Choices(names) => json!({"enum":names}),
            Source => json!({"enum":crate::widgets::sources()}),
            Metrics => {
                json!({"type":"array","minItems":1,"uniqueItems":true,"items":{"enum":METRICS}})
            }
            Strings => json!({"type":"array","items":Text.schema(Form::Complete)}),
            Command => json!({"type":"array","minItems":1,"items":{"type":"string","minLength":1}}),
            TextMap => json!({"type":"object","additionalProperties":Text.schema(Form::Complete)}),
            Background => {
                json!({"oneOf":[Text.schema(Form::Complete),{"type":"array","items":Text.schema(Form::Complete),"minItems":2,"maxItems":2}]})
            }
            Conditions => json!({
                "type":"object", "minProperties":1, "propertyNames":{"pattern":r"\S"},
                "additionalProperties":{"oneOf":[
                    {"type":["string","boolean","number"]},
                    {"type":"object","minProperties":1,"propertyNames":{"enum":COMPARISONS},
                        "additionalProperties":{"type":"number"}}
                ]}
            }),
            Members(names) => names.schema(form),
            Activities => activities(form),
            Islands(section) => islands(section, form),
            Object(section) => section.schema(form),
            Nonempty(section) => {
                let mut schema = section.schema(form);
                schema["minProperties"] = json!(1);
                schema
            }
            Named(section) => {
                json!({"type":"object","additionalProperties":section.schema(form)})
            }
            List(section) => json!({"type":"array","items":section.schema(Form::Complete)}),
        }
    }
}

pub fn layout_schema() -> Value {
    let mut schema = layout(Form::Complete, "Pleat layout");
    let name = json!({"pattern":"^[a-z0-9][a-z0-9-]*$", "not":{"const":"base"}});
    schema["properties"]["profiles"] = json!({
        "description":"Named layout fragments to apply after the main layout.",
        "type":"object", "propertyNames":name,
        "additionalProperties":{"type":"string","pattern":r"\S","not":{"pattern":r"://|\u0000"}}
    });
    schema["properties"]["machines"] = json!({
        "description":"Select a declared profile by exact hostname.",
        "type":"object", "propertyNames":{"pattern":r"^\S(?:[\s\S]*\S)?$"},
        "additionalProperties":{"type":"string","allOf":[name]}
    });
    schema["anyOf"] = json!([
        {"required":["islands"]},
        {"required":["imports"]},
        {"required":["profiles"],"properties":{"profiles":{"minProperties":1}}}
    ]);
    schema
}

fn list_edits(items: Value) -> Value {
    json!({
        "type":"object", "minProperties":1, "additionalProperties":false,
        "properties":{
            "remove": Strings.schema(Form::Complete),
            "insert":{"type":"array", "items":{
                "type":"object", "additionalProperties":false, "required":["items"],
                "properties":{"before":Text.schema(Form::Complete),"after":Text.schema(Form::Complete),"items":items},
                "oneOf":[{"required":["before"]},{"required":["after"]}]
            }},
            "append":items
        }
    })
}

pub fn fragment_schema() -> Value {
    layout(Form::Fragment, "Pleat layout fragment")
}

fn layout(form: Form, title: &str) -> Value {
    let mut schema = LAYOUT.schema(form);
    schema["$schema"] = json!("http://json-schema.org/draft-07/schema#");
    schema["title"] = json!(title);
    schema["properties"]["imports"] = json!({"type":"array","items":{"type":"string","minLength":1},
        "description":"Read these layout files in order before applying this file."});
    schema["properties"]["reset"] = json!({"type":"array","items":{"type":"string","minLength":1},
        "description":"Discard inherited fields by path before applying this file."});

    schema["definitions"] = json!({
        "island": ISLAND.schema(Form::Complete),
        "listEdits": list_edits(ADDITIONS.schema(Form::Complete))
    });
    schema
}

fn islands(section: Section, form: Form) -> Value {
    let complete = json!({"type":"array","items":{"$ref":"#/definitions/island"}});
    let declarations = if form == Form::Fragment {
        json!({"type":"array","items":section.schema(form)})
    } else {
        complete.clone()
    };
    let mut edits = list_edits(complete);
    edits["properties"]["update"] = json!({"type":"object","additionalProperties":section.schema(Form::Update),
        "description":"Change inherited islands by their explicit IDs."});
    json!({"oneOf":[declarations,edits]})
}

pub fn widget_schema() -> Value {
    let mut schema = DEFINITION.schema(Form::Complete);
    schema["$schema"] = json!("http://json-schema.org/draft-07/schema#");
    schema["title"] = json!("Pleat widget");
    schema
}

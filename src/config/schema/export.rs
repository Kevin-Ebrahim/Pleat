use super::*;
use crate::Object as Map;
use serde_json::{Value, json};

#[derive(Clone, Copy, PartialEq)]
enum Form {
    Complete,
    Update,
}

impl Section {
    fn schema(self, form: Form) -> Value {
        let properties = self
            .fields()
            .filter(|(key, _)| form == Form::Complete || *key != "id")
            .map(|(key, kind)| (key.to_owned(), kind.schema(form)))
            .collect::<Map>();
        let mut schema =
            json!({"type":"object","properties":properties,"additionalProperties":false});
        if form == Form::Complete && !self.required.is_empty() {
            schema["required"] = json!(self.required);
        }
        schema
    }
}

impl Membership {
    fn schema(self, form: Form) -> Value {
        let names = json!({"type":"array", "minItems":usize::from(self.nonempty),
            "items":{"type":"string","pattern":r"\S"}, "uniqueItems":true});
        match form {
            Form::Complete => names,
            Form::Update => json!({"oneOf":[names, edits_ref()]}),
        }
    }
}

fn edits_ref() -> Value {
    json!({"$ref":"#/definitions/listEdits"})
}

fn activities(form: Form) -> Value {
    let mut sides = json!({"type":"object","properties":{
        "left":SIDE.schema(form),"right":SIDE.schema(form)},"additionalProperties":false});
    if form == Form::Complete {
        sides["anyOf"] = json!([
            {"required":["left"], "properties":{"left":{"minItems":1}}},
            {"required":["right"], "properties":{"right":{"minItems":1}}}
        ]);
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
            Text => json!({"type":"string"}),
            Flag => json!({"type":"boolean"}),
            Integer(min, max) => json!({"type":"integer","minimum":min,"maximum":max}),
            Number(min, max) => json!({"type":"number","minimum":min,"maximum":max}),
            Positive => json!({"type":"number","exclusiveMinimum":0}),
            Choices(names) => json!({"enum":names}),
            Source => json!({"enum":crate::widgets::sources()}),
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
            Islands(section) => islands(section),
            Object(section) => section.schema(form),
            Nonempty(section) => {
                let mut schema = section.schema(form);
                schema["minProperties"] = json!(1);
                schema
            }
            Named(section) => {
                json!({"type":"object","additionalProperties":section.schema(Form::Complete)})
            }
            List(section) => json!({"type":"array","items":section.schema(Form::Complete)}),
        }
    }
}

pub fn layout_schema() -> Value {
    let mut schema = fragment_schema();
    schema["title"] = json!("Pleat layout");
    schema["anyOf"] = json!([{"required":["islands"]},{"required":["imports"]}]);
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
    let mut schema = LAYOUT.schema(Form::Complete);
    schema["$schema"] = json!("http://json-schema.org/draft-07/schema#");
    schema["title"] = json!("Pleat layout fragment");
    schema["properties"]["imports"] = json!({"type":"array","items":{"type":"string","minLength":1},
        "description":"Read these layout files in order before applying this file."});
    schema["properties"]["reset"] = json!({"type":"array","items":{"type":"string","minLength":1},
        "description":"Discard inherited fields by path before applying this file."});

    schema["definitions"] = json!({"island":ISLAND.schema(Form::Complete),"listEdits":list_edits(Strings.schema(Form::Complete))});
    schema
}

fn islands(section: Section) -> Value {
    let islands = json!({"type":"array","items":{"$ref":"#/definitions/island"}});
    let mut edits = list_edits(islands.clone());
    edits["properties"]["update"] = json!({"type":"object","additionalProperties":section.schema(Form::Update),
        "description":"Change inherited islands by their explicit IDs."});
    json!({"oneOf":[islands,edits]})
}

pub fn widget_schema() -> Value {
    let mut schema = DEFINITION.schema(Form::Complete);
    schema["$schema"] = json!("http://json-schema.org/draft-07/schema#");
    schema["title"] = json!("Pleat widget");
    schema
}

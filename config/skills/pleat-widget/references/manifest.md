# Widget manifest

A package has `widget.yaml` at its root. A single YAML file also works for
a local widget. Give command widgets an icon and an action or panel. Use a
glyph with a short `fallback`, `app:desktop-id` or a relative PNG or SVG.

## Settings

```yaml
icon: R
settings:
  message: {type: string, label: Reminder, default: Time to read}
action: [notify-send, "{settings.message}"]
```

Names start with a lowercase letter and use lowercase ASCII letters, digits
and underscores. Each setting needs a default. Add a label or description
where the name alone is unclear.

- `string` and `boolean` distinguish `"true"` from `true`.
- `integer` and `number` accept `min` and `max`. A positive integer `step`
  starts at the minimum or zero for integers.
- `choice` needs a map such as `options: {mine: My requests, review: To review}`.
  Use the key as the default and in layout overrides.

Bind QML to `widget.spec.settings.message`. In `status`, `action`, `slider.set`
or `selection.set`, use a whole quoted argument like `"{settings.message}"`.
Embedded placeholders stay literal. Keep the program fixed. Pass nonempty
values as arguments without shell interpolation.

A layout can set `widgets: {books: {use: reminder, settings: {message: Read}}}`
and place `books` in an island. This keeps personal choices across updates.

## Read status

Print one JSON object with a boolean `enabled`, even for a read-only
popup. Use `false` for a neutral icon. Only a selection with no action,
slider or activity may omit the field. If present it must be a boolean.

```yaml
icon: G
status: [./fetch-prs, "--limit", "{settings.limit}"]
interval: 300
settings:
  limit: {type: integer, default: 10, min: 1, max: 50}
popup: {qml: Panel.qml}
```

For example, `./fetch-prs` can print this response for the [panel](panels.md).

```json
{"enabled":true,"count":1,"items":[{"title":"Fix layout"}]}
```

For an empty result return `{"enabled":false,"count":0,"items":[]}`.
Exit nonzero on failure and send diagnostics to stderr.
Use a single reading for the icon and panel. Keep network calls
off the QML thread. A probe has three seconds and an action has five.
Use asynchronous fetching in the panel for slow, on-demand data.

Pleat polls on startup and every `interval` seconds, default 30. Opening a
popup or completing an action successfully also requests a refresh.
Pleat shows the active icon when `enabled` is true.
A toggle needs both `status` and `action`. Add `popup: {}` for its switch.
With both an action and a panel, left-click runs the action and right-click
opens the panel. Swap them with `interactions: {left: popup, right: action}`.

## Built-in panels

```yaml
icon: P
status: [./profile, get]
selection:
  label: Profile
  field: mode
  options: {quiet: Quiet, normal: Normal}
  set: [./profile, set, "{value}"]
```

Return `{"mode":"quiet"}` for this selection alone. The setter receives the
key. For a numeric control use a slider instead.

```yaml
icon: L
status: [./light, get]
popup: {}
slider:
  field: level
  min: 0
  max: 100
  step: 5
  set: [./light, set, "{value}"]
```

Return `{"enabled":true,"level":50}`. The positive step must divide the
range. Give each control its own field. A null reading disables adjustment.

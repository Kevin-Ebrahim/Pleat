# Write a widget

## Add a definition

Create `widgets/reading.yaml` beside your [layout](configuration.md).
Pleat uses the filename as the ID. Start with a lowercase letter or digit,
then use lowercase letters, digits or hyphens. This example calls
`notify-send` when you click the icon.

```yaml
label: Reading
icon: "󰂺"
fallback: R
action: [notify-send, "Time to read"]
```

Run `./pleat widgets` with the same `--config` path as the bar. Look for
`reading` under the available widgets. Add `reading` to an island's
`widgets` list and save. To inspect the resolved settings and file paths,
run `./pleat widgets --json`. Neither command runs the widget.

A local definition replaces a bundled file with the same ID. A broken
unplaced definition appears in the listing and makes the command exit
with an error. The active layout can still load. To change just part of
a definition, use `widgets.<id>` in the layout. You can override settings
such as `label`, `icon`, `fallback` and [styles](styling.md#inheritance).
Set `source` in the definition only. It defaults to `command`. The built-in
providers are `audio`, `battery`, `bluetooth`, `brightness`, `calendar`, `clock`,
`media`, `network`, `night-light`, `notifications`, `stopwatch`, `timer` and
`world-clock`.
Use at most one Audio control.

Use `source: notifications` for the [Omarchy notification panel](configuration.md#review-notifications).
Left-click opens the panel and right-click runs `action` to toggle Do Not
Disturb. Set `active_icon` to customise the bell when Do Not Disturb is on.

Use `source: media` for [playback controls](configuration.md#control-playback).
The default left-click opens the panel and right-click runs `action`
to play or pause. For a dedicated play button, use
`interactions: {left: action, right: popup}`.

Use `source: brightness` for a [backlight widget](configuration.md#adjust-brightness).
Add `popup: {}` for the built-in panel. Display scrolling works without
the panel. Set `interactions: {scroll: none}` to disable it.

For a custom Bluetooth or Network indicator, set `source: bluetooth` or
`source: network`. Add `popup: {}` to include the corresponding built-in
controls. The bundled widgets open them on left-click. Set
`interactions: {left: none}` to disable it.

## Read status

A command widget needs an icon and an action or panel. Write commands
as argument lists. Only run definitions and QML you trust.

For a toggle, supply an `action` and a `status` command. Have `status` print
a JSON object such as `{"enabled":true}`. Pleat checks on launch, after a
successful action and every `interval` seconds. The default is 30 seconds.
Use a whole number between 1 and 86400.

A status check times out after three seconds. An action has five seconds.
If the probe fails, Pleat dims the widget and stops using stale readings
for adjustments. Check `./pleat status` for the failing ID.

## Bind clicks and scrolling

Set `popup: {}` on a toggle for a panel with a switch. Command widgets
run their action on left-click and open a panel on right-click. If a
widget has only a panel, left-click opens it. Audio opens on left-click
and mutes on right-click.

| Setting | Supported values |
| --- | --- |
| `interactions.left`, `interactions.right`, `interactions.middle` | `action`, `popup`, `popup:<widget-id>`, `none` |
| `interactions.scroll` | `adjust`, `none` |

For example, `left: "popup:calendar"` opens Calendar under the widget
you clicked. The target needs a popup and can be absent from the bar.
If you also place it in an island, both shortcuts share the same state.
Pleat checks that the widget supports each binding. See
[panel settings](styling.md#popups) for size, motion and colours.

## Adjust a number

The [Night Light definition](../config/widgets/night-light.yaml) uses
`source: night-light` to add scheduling to a command widget. It reads a
response like `{"enabled":true,"temperature":4000}`. Its `slider.field` is
`temperature`. The slider needs a numeric field distinct from the boolean
`enabled`. Return `null` to disable adjustment until a reading is available.

Use integer `min` and `max` values. The positive `step` must divide the
range. Pleat replaces a standalone `"{value}"` argument in `set` with the
chosen number. A slider enables scrolling on the icon. Use `reverse_scroll`
to reverse the direction. You can set `label`, `unit`, `low_label`,
`high_label` and three `colors` in `"#RRGGBB"` format.

## Offer a choice

A selection creates its own panel. This example expects a `reader` command
whose status output looks like `{"mode":"quiet"}`.

```yaml
label: Reading
icon: R
status: [reader, status]
selection:
  label: Reading mode
  field: mode
  options:
    quiet: Quiet
    normal: Normal
  set: [reader, mode, "{value}"]
```

Click a row or press Tab to focus the list. Move with the arrow keys and
confirm with Enter or Space. Pleat passes the option key as one argument.
The indicator follows the next status reading. Return `null` to disable
the selector. Quote keys such as `"on"` and `"off"` so YAML reads them as text.

Give the selection a field distinct from `enabled` and the slider field.
A selection alone can omit `enabled`. Include the boolean if the widget
also has a toggle or slider.

## Choose icons

Set `icon` and optionally `active_icon` in a definition or layout override.
The bar and standard panel share the same choices.

| Example | Meaning |
| --- | --- |
| `icon: "󰖔"` | A glyph in the widget font. The default follows the system monospace font. |
| `icon: "app:spotify-client"` | A desktop entry or system icon. The `.desktop` suffix is optional. |
| `icon: "./icons/day.svg"` | A local SVG or PNG, relative to the YAML file naming it. Absolute paths work too. |

A file at `icons/day.svg` beside the layout is `../icons/day.svg` from
`widgets/reading.yaml`. Install Qt's SVG plugin, `qt6-svg` on Arch, for
SVG images. Glyphs follow `color` and `active_color`. Images keep their
colours and aspect ratio. Pleat watches local files and Omarchy's themed
icons. Omarchy's icons take precedence over Qt's system lookup.

Pleat tries the layout override before the definition. If an active icon
is missing, it tries the normal icon. A built-in widget can show its live
symbol. The final fallback is `fallback` text or `?`. Compare
`settings.icons` in `./pleat widgets --json` with `icon` in `./pleat status`
to see which choice the bar displays.

## Custom panels

Set `popup: {qml: Reading.qml}` in a definition or layout override.
Save `Reading.qml` beside the YAML file that names it. The panel shares
the icon's provider. Pleat supplies the width and the required `widget`
property. Give the body an implicit height.

```qml
import QtQuick

Item {
    required property var widget
    implicitHeight: 42
    Text {
        anchors.centerIn: parent
        text: parent.widget.active ? "Reading enabled" : "Reading paused"
        color: parent.widget.tones.ink
        font.family: parent.widget.tones.family
    }
    MouseArea {
        anchors.fill: parent
        onClicked: parent.widget.trigger()
    }
}
```

`widget.spec` holds resolved settings and `widget.data` holds the latest
reading. `widget.refresh()` asks for a new reading. A slider exposes
`hasValue`, `value` and `setValue(number)`. Use `widget.tones` for the
[panel palette and font](styling.md#popups). Use `widget.tones.focusWidth`
for focus outlines so custom controls match Pleat's built-in widgets.

Pleat reloads the named file in place. A missing file fails validation.
A QML syntax error appears in the panel when it loads. Imported child
components can stay cached. Restart after changing those files if the
old view persists. Keep slow work in a separate process. Custom QML runs
on the bar's UI thread and can freeze the entire bar.

### Scrolling in a custom panel

Pleat scrolls a tall popup body automatically. For a separate vertical
`ListView` or `Flickable` inside it, import `qs` and attach `PanelScroll`
to `contentY`. Pass the widget to honour its override of the
[shared trackpad speed](configuration.md#adjust-two-finger-scrolling).

```qml
import QtQuick
import qs

ListView {
    id: list
    required property var widget
    implicitHeight: 160
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    PanelScroll on contentY { widget: list.widget }
    model: 20
    delegate: Text {
        required property int index
        height: 32
        text: "Item " + (index + 1)
        color: list.widget.tones.ink
    }
}
```

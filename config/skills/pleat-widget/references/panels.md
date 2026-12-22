# Custom panels

Set `popup: {qml: Panel.qml}` beside the icon in `widget.yaml`. Pleat supplies
the width, background, outer scrolling and a required `widget` property.
Give the body an implicit height. This panel reads the
[status example](manifest.md#read-status). The helper must include
a boolean `enabled` even though the panel only displays `count`.

```qml
pragma ComponentBehavior: Bound
import QtQuick
import qs

Column {
    id: panel
    required property var widget
    spacing: 8

    PanelNote {
        tones: panel.widget.tones
        text: panel.widget.failed ? "Could not fetch requests"
            : panel.widget.data.count === undefined ? "Checking…"
            : panel.widget.data.count === 0 ? "No open requests"
            : panel.widget.data.count + " open"
    }
    PanelButton {
        tones: panel.widget.tones
        label: "Refresh"
        onActivated: panel.widget.refresh()
    }
}
```

## What the panel can read and change

| Member | Use |
| --- | --- |
| `widget.spec.id` | The layout instance ID. Two instances of one package can have different IDs. |
| `widget.spec.settings` | Bind to resolved values so layout edits take effect. |
| `widget.tones` | The palette, font and motion settings for this panel. |
| `widget.data` | A command's last status object. Fields may be absent on startup or failure. |
| `widget.active`, `widget.failed` | Check failure first. An old active icon can survive a failed probe. |
| `widget.refresh()` | Request another status reading. |
| `widget.trigger()` | Run the widget action. |
| `widget.hasValue`, `widget.value`, `widget.setValue(n)` | For sliders, disable adjustments until a reading is available. |

Let the provider own the reading. Panels can disappear on close. Keep
search text or a temporary selection in the view. For saved data, see
[WidgetStore](activities.md#save-a-session).

## Shared controls

Use `import qs` and pass `tones: panel.widget.tones` to the controls in this table.
These are the controls Pleat supports for custom panels. Other exports
include internal providers and shell components.

| Control | Inputs and events |
| --- | --- |
| `PanelTitle` | Set `text` and width in a header with a fixed height. Long titles elide. |
| `PanelNote` | Set `text` for a wrapping explanation or error. |
| `PanelButton` | Set `label` and handle `onActivated`. Use `primary: true` for the main action. |
| `PanelIconButton` | Supply `label`, `icon` and `fallback`. Handle `onActivated`. Set `pending` while waiting. |
| `CopyButton` | Supply `subject` and `value`. It copies the text and confirms the copy. |
| `RadioToggle` | Supply `label`, `checked` and `busy`. Handle `onToggled` and bind `checked` to confirmed state. |
| `SegmentedControl` | Set width, `labels` and `selectedIndex`. Use `onChosen: index => ...`. |
| `PanelField` | Set width and `hint`. Read `input.text` in `onAccepted`. |
| `Spinner` | Bind `active` to a pending operation. |
| `FocusRing` | Place inside a custom focusable item. It follows the parent's active focus. |

For measured progress use `ProgressTrack`. Set width and height, bind
`value` to a fraction between 0 and 1, `color` to the track background
and `fillColor` to the progress colour. It takes colours directly.
Keep a readable value beside it.

To open a link, add `import Quickshell` and use a PanelButton with
`onActivated: Quickshell.execDetached(["xdg-open", row.url])`. Have the
helper check the expected HTTPS host and path before returning the URL.
Keep external titles as plain text.

For an inner vertical ListView, add `PanelScroll on contentY { widget: panel.widget }`,
give the list a bounded height and set `clip: true`.

## Fit the bar

Use the [design guide](design.md) for layout and visual hierarchy.
For custom Text, set `font.family` to `tones.family` and `textFormat` to
`Text.PlainText` for external data.

Shared buttons handle pointer and keyboard input. For a custom target,
support Tab, Enter and Space and show focus with FocusRing or a border
bound to `tones.focusWidth`. Keep focus visible without moving the label.
See [motion](motion.md) for custom feedback and reduced motion.

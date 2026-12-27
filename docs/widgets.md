# Write a widget

- **Get started** · [Templates](#try-a-starter) · [Validation](#check-a-widget-before-running-it) · [Preview settings](#try-settings-without-editing-yaml) · [Codex](#compare-designs-with-codex)
- **Manage widgets** · [Install and update](#install-and-update-widgets) · [Inspect](#inspect-a-widget) · [Share](#share-a-widget-folder) · [Remove](#check-a-change-or-remove-a-widget)
- **Define a widget** · [YAML](#add-a-definition) · [Multiple instances](#use-one-definition-more-than-once) · [Settings](#configure-a-widgets-settings) · [Status](#read-status) · [Icons](#choose-icons)
- **Add controls** · [Island activities](#add-an-island-activity) · [Clicks and scrolling](#bind-clicks-and-scrolling) · [Numbers](#adjust-a-number) · [Choices](#offer-a-choice) · [Custom panels](#custom-panels)

## Try a starter

Run `pleat widget new` in a terminal where you want to create the widget.
Enter `reading-note`, choose `popup` by name or number, then answer `y` to
start the preview. Press Enter at the preview prompt to keep the files and
try them later.

To skip the prompts, pass the directory and template directly. These
commands create the same note, check it and start a preview. For a
portable copy or checkout, [adjust the command and example paths](installation.md#which-copy-am-i-running).

```sh
pleat widget new reading-note --template popup
pleat widget check reading-note
pleat widget preview reading-note
```

Click the note icon to open the panel. In `reading-note/widget.yaml`,
change `Time to read` to the text you want on the clipboard and save.
The open panel updates. Click the copy icon to try it. Edit
`reading-note/Panel.qml` to change the panel itself.

The preview runs alongside your bar and uses the current Omarchy theme.
It keeps its own saved widget state. Press Ctrl+C in the preview terminal
to close it. Commands such as `pleat stop` still target your regular bar.

The terminal shows which file changed and which revision the preview
accepted. If Pleat rejects an edit to `widget.yaml`, the previous revision
stays on screen. Fix the highlighted line and save again.

Before the preview reports `Ready`, a QML activity must load and supply a
boolean `active` property. If you name a shortcut, the activity must also
supply `trigger()`.

A popup loads when you open it. If you edit the panel while the definition
is invalid, Pleat waits for a valid save before opening the edited panel.
If you break `Panel.qml`, Pleat can accept the definition and report an error
when you click the note. Save the fix with the popup open to see it reload.
Use `pleat widget preview reading-note --verbose` to include Quickshell logs.

In scripts, always pass a directory to `widget new`. If you omit it and
redirect input or output, Pleat exits with status 2. The default template
is `command`. Choose another with `--template`.

| Starter | What you get |
| --- | --- |
| `command` (default) | A single `widget.yaml` that calls `notify-send` with a configurable message. |
| `popup` | A note and a QML panel that uses Pleat's copy button. |
| `activity` | A counter on the dynamic island. Middle-click to add or click to open its controls. |

![The command starter adds a book icon. The popup shows a note with a copy button. The activity shows a counter with Reset and Add buttons.](images/starters.webp)

The last part of the directory path becomes the widget ID. Pleat creates
the folder and leaves your layout alone. Choose a fresh name. An existing
folder or a neighbouring YAML file with the same ID blocks creation.

### Check a widget before running it

Both `widget check` and `widget preview` accept a package directory, its
`widget.yaml` or a single-file definition such as `widgets/reading.yaml`.
Pleat treats `widgets/widget.yaml` as a single file with the ID `widget`.
For a package named `widgets`, pass the directory instead.

Omit the path to use the current directory. Both commands ignore personal
layouts and profiles. Run `pleat check` on the full layout to test saved
settings and links to other widgets.

`pleat widget check` validates the YAML, setting defaults, file references
and package helper permissions. It lists the files and shows the command
arguments with the effective settings filled in. Add `--json` for the
resolved preview layout or error and the list of watched paths.

The check runs no commands and loads no QML. It cannot catch QML syntax
errors or missing programs on `PATH`. Review scripts and QML before using
`widget preview`. It runs them with your permissions.

### Try settings without editing YAML

Copy Tally into a fresh directory so you can edit it during the preview.
Middle-click the counter to add five reps.

```sh
cp -R ~/.local/lib/pleat/config/examples/widgets/tally ./tally
pleat widget check ./tally --set increment=5
pleat widget preview ./tally --set increment=5 --set unit=rep
```

Repeat `--set` for each setting. Pleat checks every value in order. If you
repeat a key, the last value wins. Quote arguments that contain spaces,
such as `--set message="Read one page"`.

Lower the maximum increment in `tally/widget.yaml` to 4 and save.
The preview checks the arguments again and keeps the last accepted
revision. Restore the maximum and save to recover. The overrides expire
when you exit. They never change the YAML or your regular bar.

### Compare designs with Codex

With the [Pleat widget skill](installation.md#widget-authoring-skill),
you can try several designs in one preview. Start a new Codex session
in your widget folder and describe what you want to compare.

> $pleat-widget Prototype a bus departures popup. Let me switch between
> a list ordered by departure time, a view grouped by route and a view
> showing only my usual stops. Use the same sample departures in each.

Review the scripts and QML before running the preview. Try each layout
with the same task, such as finding the next bus home. Once you've chosen
a design, ask Codex to keep it and remove the picker. You can then
[check the widget](#check-a-widget-before-running-it) and install it.

## Install and update widgets

Install the note from the starter above.

```sh
pleat widget install ./reading-note --dry-run
pleat widget install ./reading-note
pleat widget list
```

Pleat copies the package to `~/.config/pleat/widgets/reading-note/` and
leaves your layout alone. Run `pleat edit`, add `reading-note` to an
island's `widgets` list and save. For an activity such as Tally, add
its ID to [the dynamic island](configuration.md#show-activities-around-the-clock) instead.

Keep editing the original folder. Run `pleat widget update reading-note`
to copy your changes to the bar. Keep personal settings in your layout.
If you edited the installed copy, save your changes elsewhere and restore
the original files and permissions before you update or remove it.

### Install from Git

Review the widget and its updates before installing. Scripts and QML run
with your permissions. A running bar can load the new code as soon as you
install or update a widget that your layout already uses.

Replace this example URL with a public HTTPS Git repository that has
`widget.yaml` at its root. Leave credentials out of the URL.

```sh
pleat widget install https://example.org/widgets/reading.git --as books --ref v1
pleat widget update books --ref main --dry-run
pleat widget update books --ref main
```

By default, Pleat uses the folder or repository name as the ID and
follows the repository's default branch. Use `--as` to avoid a name
conflict. Use `--ref` to choose a branch or tag. Later updates reuse the
last source and ref. Pleat fetches updates only when you ask.

### Find where a package is used

Run `pleat widget show reading-note` to see the installed files, source and
local edits. The first section describes the selected profile. The package
section lists references across profiles, including saved shortcuts and
their source lines.

`pleat widget list` reads local packages without fetching updates. Use
`--unused` to find packages with no references in the profiles Pleat
checked. Use `--modified` to find local edits. Combine the flags to find
packages that meet both conditions.

Pleat warns when a profile file is missing and limits the results to
the profiles it checked. If an existing profile fails to load, Pleat
still shows known uses, but `--unused` stops with an error.

Run `pleat widget list --json` for the source, Git commit and local edit
status of each managed package. Run `pleat widgets` for the full catalogue,
including bundled widgets and files you placed there yourself.

### Check a change or remove a widget

Use `--dry-run` to see which files and permissions would change. Pleat
flags executable helpers and shows version changes when the widget declares
a version. A Git dry run fetches the requested ref and compares commits.
Pleat stages the dry run in `widgets/` or its nearest existing parent.
You need permission to write there. Pleat removes the temporary directory
and leaves the installed copy, receipt and layout alone.

```sh
pleat widget update reading-note --dry-run
pleat widget remove reading-note --dry-run
```

Pleat checks the base layout and each available profile. The report names
any profiles it skipped because their files were missing. To check another
setup, pass `--config path/to/pleat.yaml` to each command. Layouts in one
directory share its `widgets/` folder. Pleat checks only the selected layout
and its profiles.

An unrelated broken widget can stay broken while you update the note.
If the new version rejects a saved setting, the report shows the value,
where you set it and how the allowed values changed. The installed copy
stays in place.

If the layout imports a file from the package, Pleat blocks updates that
change or remove that file. The same rule applies to profile files, theme
files and widget definitions linked into the package. To edit one of
these files, copy it outside the package and point the layout or link
at the copy.

When restoring a copied layout, run `pleat check` first. Warnings about
missing definitions in unplaced widgets and their shortcuts let you
restore them before you add those widgets to the bar.

Install the missing packages one at a time.
Each install lists the definitions still missing across the checked profiles.
Run `pleat check` after the last install.

To remove the note, follow the file and line references in the dry run.
Remove its placements, aliases and popup shortcuts, including shortcuts on
widgets you haven't placed. If another widget uses a QML file or helper
from the note's folder, point it to a replacement. Then run
`pleat widget remove reading-note`. Your source folder stays intact.

## Inspect a widget

Run `pleat widgets` to see which instances the selected layout uses.
Each row shows the instance ID, its definition and where it appears.
For a popup, look for the widget and gesture that open it. The catalogue
also lists unplaced instances and available local and bundled definitions.

Inspect the two counters in the bundled example.

```sh
pleat widgets --config ~/.local/lib/pleat/config/examples/instances.yaml
pleat widget show tally --config ~/.local/lib/pleat/config/examples/instances.yaml
pleat widget show reps --config ~/.local/lib/pleat/config/examples/instances.yaml
```

`tally` is the definition. Its detail view lists the allowed settings and
both counters under **Used by**. The `reps` instance shows why a click
adds two reps. Look for the file and line beside `increment`. A reset
shows where the layout restored the default.

`pleat widgets show` is an alias for `pleat widget show`. Both read the
files on disk and accept the same `--config` and `--profile` as
`pleat widgets`. Use `pleat status` to check what the bar last accepted.

If an instance and a definition share an ID, Pleat shows the instance
first. An override can supply a field the definition lacks. In that
case the instance can work even if Pleat warns about the defaults.
An invalid instance still appears under **Used by**. Run
`pleat widget show <instance-id>` to see its error.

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

Run `pleat widgets` with the same `--config` path as the bar. Look for
`reading` under the available widgets. Add `reading` to an island's
`widgets` list and save. To inspect the resolved settings and file paths,
run `pleat widgets --json`. Neither command runs the widget.

A local definition replaces a bundled file with the same ID. A broken
unplaced definition appears in the listing and makes the command exit
with an error. The active layout can still load. To change just part of
a definition, use `widgets.<id>` in the layout. You can override settings
such as `label`, `icon`, `fallback` and [styles](styling.md#inheritance).
Set `source` in the definition only. It defaults to `command`. The built-in
providers are [`ai-usage`](usage.md#codex-usage), `audio`, `battery`, `bluetooth`,
`brightness`, `calendar`, [`camera`](configuration.md#camera), `clock`,
`media`, [`microphone`](configuration.md#microphone), `network`, `night-light`,
`notifications`, [`quick-access`](usage.md#quick-access),
[`recording`](configuration.md#screen-recording), `resources`, `stopwatch`, `timer`,
[`tray`](usage.md#system-tray), [`weather`](configuration.md#weather) and `world-clock`.
Use at most one Audio control.

Use `source: resources` with [metrics and a monitor command](configuration.md#resource-monitors)
to customise the resource panel. See the [bundled definition](../config/widgets/resources.yaml).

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

## Share a widget folder

Share the original source folder or publish it as a Git repository.
The [Tally package](../config/examples/widgets/tally) contains two files.
If you [copied Tally](#try-settings-without-editing-yaml), run
`pleat widget install ./tally` to install the counter and its panel.

```text
widgets/
  tally/
    widget.yaml
    Tally.qml
```

Include only files the widget needs. Pleat copies hidden files too, except
for the top-level `.git` directory. Leave out symlinks, Git submodules and
the `.pleat-install.json` receipt that Pleat adds to installed copies.
Validate the folder on its own with `pleat widget check ./tally`.

The folder name supplies the default ID. Write the same fields in `widget.yaml`
as in a single-file widget. Both formats accept optional metadata.

```yaml
metadata:
  name: Tally
  description: Count marks from the dynamic island.
  version: "1.0.0"
  author: Pleat
label: Tally
icon: "󰎠"
fallback: "#"
activity: {qml: Tally.qml, shortcut: Add}
settings:
  increment:
    type: integer
    label: Increment
    description: How many to add with each click.
    default: 1
    min: 1
    max: 10
  unit:
    type: choice
    label: Unit
    default: mark
    options: {mark: Marks, set: Sets, rep: Reps}
```

If you include `metadata`, supply a `name`. You can add `description`,
`version`, `author`, `license` and `homepage`. Use nonempty text for each.
The catalogue shows the name and version. The bar uses `label`.
Use the [widget editor schema](configuration.md#get-completions-in-your-editor)
for both formats.

Icons and QML resolve beside the file that names them. To ship a script
with a package, make it executable and use a command such as
`status: [./read, --json]` in `widget.yaml`. Pleat resolves a program
starting with `./` beside the package manifest for `status`, `action`,
`slider.set` and `selection.set`. A script that needs a sibling file should
locate it relative to the script itself.

Review any scripts and QML before enabling a package. Widgets run with
your permissions. If you move `widgets/tally.yaml` into a package, remove
the old file after checking the copy. Pleat reports a conflict if both
formats define the same ID in one directory.

## Use one definition more than once

Give each instance its own ID under `widgets`. Set `use` to the name of a
package, single-file widget or bundled definition. Place the instance IDs
in your layout.

```yaml
islands:
  - widgets: [study, rest]

widgets:
  study: {use: timer, label: Study}
  rest: {use: timer, label: Break}
```

These timers have separate controls and saved sessions. To open one from
another widget, bind a click to `"popup:study"`. To show it in the dynamic
island, add `study` to `dynamic.activities`. Use the same ID wherever you
want the same timer. The single Audio control limit still applies.

Each instance starts with the definition on disk. For example, changes to
`widgets.timer` affect the instance called `timer`. To style both `study`
and `rest`, use a [shared style](styling.md#inheritance). An explicit
`use` takes precedence over the instance's own filename. It always looks
up a definition directly, so instances cannot inherit from other instances.

## Configure a widget's settings

The [two counters example](../config/examples/instances.yaml) uses Tally
twice. The left counter adds one set per click. The right adds two reps.

```yaml
widgets:
  sets: {use: tally, label: Sets, settings: {unit: set}}
  reps: {use: tally, label: Reps, settings: {unit: rep, increment: 2}}
```

Use the option key (`rep`) in the layout. The label (`Reps`) is for
display. Omit a setting to use its default. A profile can override just
one value or use `reset: [widgets.reps.settings.increment]` to go back
to the default.

[Inspect the counters](#inspect-a-widget) without starting another bar.
The catalogue puts `sets` to the left of the clock and `reps` to the right.
`widget show tally` lists the settings and their defaults. Run `widget show reps`
to see where the example sets `increment` to `2` and `unit` to `rep`.

For scripts, add `--json` to `widgets`. Each entry lists declarations in
`setting_definitions` and the values the widget receives in `settings.settings`.

To [preview the layout](configuration.md#preview-a-layout), stop the bar
and copy the examples to a fresh directory. Keep `instances.yaml` and
its `widgets/` directory together.

```sh
cp -R ~/.local/lib/pleat/config/examples ./demo-counters
pleat --config demo-counters/instances.yaml
```

Click a counter to open its panel or middle-click to add directly.
In `demo-counters/instances.yaml`, change `increment: 2`
to `increment: 3` and save. The button changes to **Add 3** and both
counts stay intact. Restarting the bar or editing Tally's QML resets them.

### Declare settings in a definition

Use `settings` in a widget file or package manifest as in the
[Tally example](#share-a-widget-folder). Start each name with a lowercase
letter and use lowercase ASCII letters, digits and underscores. Give each
setting a `type` and a `default`. You can add a `label` and `description`.

| Type | Accepted values |
| --- | --- |
| `boolean` | `true` or `false` |
| `integer` | Signed 32-bit whole numbers. Optional `min`, `max` and positive whole `step`. Steps start at `min` or zero. |
| `number` | Whole or decimal numbers. Optional `min` and `max`. |
| `string` | Text. Quote values such as `"true"` to keep them as text. |
| `choice` | One key from the required `options` map. Give each key a display label. |

Pleat checks defaults even when the layout supplies a value. Run
`pleat check` with your layout to catch misspelled keys, wrong types
and values outside the allowed range. A failed reload keeps the last
working settings.

### Use a setting in QML or a command

Read `widget.spec.settings.increment` in a QML activity or panel. Bind
the property so it follows edits while the widget is running.

Command widgets can take a setting as one argument. For example, change
the [Reading widget](#add-a-definition) to make its reminder configurable.

```yaml
icon: R
settings:
  message: {type: string, default: Time to read}
action: [notify-send, "{settings.message}"]
```

Use a whole argument in `status`, `action`, `slider.set` or `selection.set`.
Pleat expands it once and preserves spaces and quotes. Keep the executable
fixed and pass the value as data. Embedded placeholders such as
`"--name={settings.name}"` stay literal. Arguments must be nonempty and
free of null characters. Setters reserve `"{value}"` for the control's
current value. Changing a command argument restarts that widget's provider.

## Read status

A command widget needs an icon and an action or panel. Write commands
as argument lists. Only run definitions and QML you trust.

For a toggle, supply an `action` and a `status` command. Have `status` print
a JSON object such as `{"enabled":true}`. Pleat checks on launch, after a
successful action and every `interval` seconds. The default is 30 seconds.
Use a whole number between 1 and 86400.

A status check times out after three seconds. An action has five seconds.
If the probe fails, Pleat dims the widget and stops using stale readings
for adjustments. Run `pleat status --json` and look for
`"failed": true` in the `widgets` list. The `id` identifies the widget.

## Add an island activity

Run `pleat --config ~/.local/lib/pleat/config/examples/custom-activities.yaml` to try
[Memory](../config/examples/widgets/memory.yaml) and
[Tally](../config/examples/widgets/tally/Tally.qml). Click Tally to open its
controls or middle-click it to add a mark. Middle-click the time and
start a timer to try the [activity switcher](configuration.md#switch-activities).

### Show a command's progress

Suppose `backup status` prints `{"enabled":true,"progress":72}` during a
backup and `{"enabled":false}` when it finishes. Save this definition as
`widgets/backup.yaml` beside your layout.

```yaml
label: Backup
icon: "󰁝"
fallback: B
status: [backup, status]
interval: 5
activity:
  field: progress
  unit: "%"
  completion: Backup finished
```

Add `backup` to the centre island's `dynamic.activities` list. Pleat shows
the icon and `72%` while `enabled` is true. Use `activity: {}` for just
the icon. A missing or empty reading also leaves the icon in place.
`field` accepts a string or number from the status object.

Pleat shows `completion` when two consecutive successful checks go from
true to false. If stopping early looks the same as finishing, omit
`completion`. A failed check hides the activity and breaks the sequence.
Look under `activities.failed` in `pleat status --json` for failed IDs.

The right button opens the panel by default. To run a command there,
set `action: [backup, pause]` on the widget and `shortcut: Pause` under
`activity`. A second reading takes the button's place. Middle-click the
first reading or focus it and press Space to keep using the shortcut.
Use [a custom panel](#custom-panels) for more controls.

### Keep state in QML

For a counter or another activity with its own logic, put the QML file
beside the YAML file that names it. The [Tally definition](../config/examples/widgets/tally/widget.yaml)
uses `activity: {qml: Tally.qml, shortcut: Add}`. The QML file supplies
the state and action, so leave out `status`, `interval` and `action`.

```qml
import QtQuick

QtObject {
    required property var widget
    property int count: 0
    readonly property bool active: true
    readonly property string text: String(count)
    function trigger() { count += widget.spec.settings.increment }
}
```

Pleat passes the widget to the object. Set `active` to control visibility.
Supply `trigger()` for a named shortcut. To announce completion, set
`active` to false and call `widget.activityCompleted("Set finished")`.

Keep state on the object. Pleat recreates views as you switch activities.
An optional `indicator` component replaces the icon in an 18 × 18 slot.
Pleat handles input there. A `panel` component supplies the fold-down
body. Give it an implicit height and use `widget.tones` for colours and type.
If you also set `popup.qml`, the standalone popup uses that file. The
island uses the activity's `panel` and falls back to `popup.qml` if omitted.
Editing the named QML file recreates the object and resets its local state.
To keep a count across edits and restarts, [save a session with WidgetStore](../config/skills/pleat-widget/references/activities.md#save-a-session).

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
the selector. You can use `on` and `off` as option keys. Quote keys such as
`"true"` and `"false"` to keep them as text.

Give the selection a field distinct from `enabled` and the slider field.
A selection alone can omit `enabled`. Include the boolean if the widget
also has a toggle, slider or island activity.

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
`settings.icons` in `pleat widgets --json` with the `icon` field
for that widget in `pleat status --json` to see what the bar displays.

## Custom panels

See the [panel API and shared controls](../config/skills/pleat-widget/references/panels.md)
for a status panel with a refresh button and keyboard focus guidance.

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

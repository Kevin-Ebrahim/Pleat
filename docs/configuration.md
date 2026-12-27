# Configure the bar

These commands use the installed copy. For a portable copy or checkout,
[adjust the command and example paths](installation.md#which-copy-am-i-running).

- **Layouts** · [Choose a file](#choose-the-file) · [Preview a layout](#preview-a-layout) · [Arrange the bar](#arrange-the-bar) · [Recover from an edit](#recover-from-an-edit)
- **Files and profiles** · [Imports](#split-a-layout-across-files) · [Profiles](#share-a-layout-across-machines) · [YAML values](#write-yaml-values) · [Editor completions](#get-completions-in-your-editor)
- **Dynamic island** · [Set up activities](#show-activities-around-the-clock) · [Switch activities](#switch-activities) · [Player](#open-the-player) · [Volume and brightness](#show-volume-brightness-and-night-light)
- **Widgets** · [Workspaces](#workspaces) · [Clock and timers](#clock-and-time-tools) · [Weather](#weather) · [Resources](#resource-monitors) · [Overrides](#widget-definitions-and-overrides) · [Saved settings](#saved-widget-settings)

## Choose the file

Pleat uses the first match at startup.

1. The path you pass with `--config`.
2. `$XDG_CONFIG_HOME/pleat/pleat.yaml`, usually `~/.config/pleat/pleat.yaml`.
3. The [bundled layout](../config/pleat.yaml).

Run `pleat edit` to open your personal layout in `$VISUAL`, `$EDITOR`
or `vi`, in that order. Pleat copies the bundled layout on the first edit.
Use `pleat init` to create the file without opening an editor and print
its path. Both commands preserve an existing file.

A bar using the bundled layout picks up your first edit automatically.
A bar started with `--config` keeps using that file until you restart it.
Pleat watches the selected file, its imports, placed widgets and activity
definitions, local assets and the current Omarchy palette.
`pleat reload` asks it to check that same layout again.

To check a file without applying it, run
`pleat check --config ~/.local/lib/pleat/config/examples/split.yaml`.
Add `--json` to inspect resolved settings and watched paths.

Run `pleat status` to see the file, profile and revision the bar accepted.
Use `pleat status --json` for the full state. Piping `status` also gives
you JSON.

`pleat reload` waits for the bar to finish checking. If the file watcher
already applied your edit, the command reports the current revision. A
rejected edit leaves the previous revision running. Pleat writes the
reason to stderr. The exit code still reports whether the request reached
the bar. Use `pleat check` to test validity in a script.

## Split a layout across files

Try the [modular layout](../config/examples/modular.yaml) in a fresh
directory without changing your running bar.

```sh
pleat init --modular --config demo/pleat.yaml
pleat check --config demo/pleat.yaml
```

The starter puts widget placement in `parts/bar.yaml` and colours and
fonts in `parts/appearance.yaml`. The main file adds two laptop controls.
Delete the `islands` block below to use the same files on a desktop.

```yaml
imports:
  - parts/bar.yaml
  - parts/appearance.yaml

islands:
  update:
    system:
      widgets:
        insert:
          - before: bluetooth
            items: [brightness]
        append: [battery]
```

If the main file already exists, `init --modular` prints its path and
leaves it alone. When creating a layout, Pleat stops if `parts/` already
exists. You can add `imports` to an existing layout by hand.

Pleat reads local files in the order listed, applying each file's own
imports first. Later files override earlier ones. The main file wins over its imports.
Mappings merge field by field. A plain list replaces the entire earlier
list, so move your existing `islands` list into the shared file before
trying the edits above.

Each fragment can supply part of the layout. Pleat checks the field names,
types and ranges in every file it reads, including overrides for unplaced
widgets. If an old fragment sets `widgets.audio.size` to `false`, remove it
or give it a size from 10 to 28. Setting a valid size in a later file no
longer hides the error.

Pleat checks placement and colour references after combining the files.
You can use a colour from a palette that the main layout supplies.
`pleat check` loads widget definitions only when the layout uses them.

Give an island an explicit `id` such as `system` to edit it by name. Pleat
applies these operations in order, regardless of their order in the file.

| Operation | Example |
| --- | --- |
| `remove` | `remove: [battery]` |
| `insert` | `insert: [{after: audio, items: [media]}]` |
| `append` | `append: [brightness, battery]` |
| `update` (islands only) | `update: {system: {gap: 8}}` |

For `islands`, use island IDs as targets and full island definitions as
new items. Inside an island update, you can edit `widgets`,
`dynamic.feedback` and `dynamic.activities`. If you split activities into
`left` and `right`, edit each list separately.

To drop an inherited setting, add `reset: [widgets.audio.size, islands.system.gap]`
at the top level. Pleat removes those fields before applying the rest of
the file. Normal style defaults still apply. Pleat rejects missing or ambiguous
targets. If both `system` and `system.defaults` are island IDs, quote the ID
inside the path. Use `reset: ['islands."system.defaults".gap']` for the
second island or `reset: ['islands."system".defaults.gap']` for the first
island's widget gap.

The same quoting works for mapping keys. For a preset called `small.laptop`,
use `reset: ['styles."small.laptop".size']`. Inside a double-quoted name,
write `\"` for a quote and `\\` for a backslash. Island selectors use explicit
IDs. A number in a mapping such as `bar.workspaces.labels.1` is a key.

Keep widget definitions in `widgets/` beside the main file. Relative paths
for imports, icons and QML start beside the YAML file that names them.
Review shared files before running them. They can specify commands and QML.
If a save breaks an import, the bar keeps its last working layout and
checks again when you fix the file.

## Share a layout across machines

Keep the common layout in one file. Give each machine a profile only
when its controls differ. The [profiles example](../config/examples/profiles.yaml)
uses the same bar and colours on every machine.

```yaml
imports: [parts/bar.yaml, parts/appearance.yaml]

profiles:
  laptop: parts/laptop.yaml
  focus: parts/focus.yaml

machines:
  my-laptop: laptop
```

Replace `my-laptop` with the exact output of `uname -n`. Quote hostnames
that look like numbers or booleans. Other machines use the base layout.
Several hostnames can share a profile.

The [laptop profile](../config/examples/parts/laptop.yaml) adds Brightness
and Battery. The [focus profile](../config/examples/parts/focus.yaml) keeps
only Night Light and Audio on the right. Compare them without changing
your running bar.

```sh
pleat check --config ~/.local/lib/pleat/config/examples/profiles.yaml --profile base
pleat check --config ~/.local/lib/pleat/config/examples/profiles.yaml --profile laptop
pleat check --config ~/.local/lib/pleat/config/examples/profiles.yaml --profile focus
```

Use `--profile` with `run`, `start`, `check` or `widgets`. It takes precedence
over `PLEAT_PROFILE`, then the hostname match. `base` skips the profile.
An explicit choice lasts for that launch, including reloads. With automatic
selection, editing `machines` switches the running bar on save. After a
hostname change, run `pleat reload`.

Declare `profiles` and `machines` only in the main file. Use lowercase
letters, digits and internal hyphens for profile names. Pleat reserves
`base`. Each profile points to a local [fragment](#get-completions-in-your-editor)
and can use imports, resets and list edits. Pleat applies the selected
fragment last. It reads and watches only that profile and its imports
alongside the main layout. Check each profile separately before sharing.

## Write YAML values

Use `true` and `false` for switches. Pleat reads `on`, `off`, `yes`, `no`
and times such as `12:30` as text. Quote hex colours such as `"#ffb47f"`
because an unquoted `#` starts a comment.

If you used Pleat 0.2, check switches and style rules when upgrading.
Replace boolean `yes` or `on` with `true` and `no` or `off` with `false`.
Leading zeros now keep a number decimal, so `012` means twelve. Use
`0o12` for octal. Pleat reads `1e3` as a number. Quote numeric labels
and command arguments to keep them as text. In style rules, write decimal
fractions without separators, such as `1.01`. If a command reports elapsed
seconds as a number, match `750.5` instead of `12:30.5`.

## Get completions in your editor

Export the JSON schemas from the copy of Pleat you run.

```sh
pleat schema layout > layout.schema.json
pleat schema fragment > fragment.schema.json
pleat schema widget > widget.schema.json
```

Save the files beside `pleat.yaml`. If your editor uses the YAML language
server, put this comment at the top of `pleat.yaml`.

```yaml
# yaml-language-server: $schema=./layout.schema.json
```

In `parts/appearance.yaml`, use `# yaml-language-server: $schema=../fragment.schema.json`.
The fragment schema accepts files that supply just a few settings.
In `widgets/reading.yaml`, use `# yaml-language-server: $schema=../widget.schema.json`.
In `widgets/tally/widget.yaml`, use `# yaml-language-server: $schema=../../widget.schema.json`.
The widget schema offers `source` in the definition. The layout schema leaves
it out of widget overrides. For [custom settings](widgets.md#configure-a-widgets-settings),
the widget schema checks the declarations. The layout schema accepts scalar
values. Run `pleat check` to match each value to its widget's declaration.

The same check catches missing panels and unsupported actions.
Regenerate the schema files after upgrading Pleat.

## Preview a layout

Stop the running bar with `pleat stop` before trying another layout.
Run one of these commands in the foreground. Press Ctrl+C to finish,
then run `pleat start` to return to your personal layout.

| Layout | Command |
| --- | --- |
| Split controls | `pleat --config ~/.local/lib/pleat/config/examples/split.yaml` |
| Top notch | `pleat --config ~/.local/lib/pleat/config/examples/notch.yaml` |
| Individual pills | `pleat --config ~/.local/lib/pleat/config/examples/pills.yaml` |
| Dynamic island | `pleat --config ~/.local/lib/pleat/config/examples/dynamic-island.yaml` |
| Clock and time tools | `pleat --config ~/.local/lib/pleat/config/examples/time.yaml` |
| Weather in Johannesburg | `pleat --config ~/.local/lib/pleat/config/examples/weather.yaml` |

For a portable copy or checkout, run the command from its directory.
For example, use `./pleat --config config/examples/dynamic-island.yaml`.

To customise an example, copy it to a new file and pass that path with
`--config`. Save your changes to see them on the bar. An update replaces
the installed examples.

## Saved widget settings

The installed bar and every checkout share `$XDG_STATE_HOME/pleat/`,
usually `~/.local/state/pleat/`. Widgets with the same type and ID share
settings across layouts. For example, `clock/bar.clock.ini` stores the
bar clock's choices separately from `clock/clock.ini`. The
[queue swipe hint](#replay-the-queue-swipe-hint) applies to all media widgets.

To try a layout with fresh settings, run
`XDG_STATE_HOME="$(mktemp -d)" pleat --config ~/.local/lib/pleat/config/examples/time.yaml`.

On first launch, Pleat imports saved preferences from
`quickshell/by-shell/` under the same state directory. It keeps the most
recently modified valid copy of each widget's settings. If two copies
have the same timestamp, the first shell ID in alphabetical order wins.
Pleat reports conflicts in the terminal and leaves the originals and
any existing Pleat settings untouched.

## Arrange the bar

An island groups widgets at the `left`, `center` or `right` of the bar.
The default position is `right`. Islands at the same position appear in
file order. This layout puts eight pixels between the two groups on the
right and four pixels between Network and Battery.

```yaml
bar:
  gap: 8
islands:
  - id: controls
    widgets: [night-light, audio]
  - id: status
    gap: 4
    widgets: [network, battery]
```

Use each widget ID once. Every island needs at least one widget. Give
islands distinct IDs or let Pleat number them in order.

Workspaces appear on the left and the clock in the centre. To group them
with Audio, use `widgets: [bar.workspaces, bar.clock, audio]`. Hide a
standalone element with `bar.clock.visible` or `bar.workspaces.visible` set
to `false`. Use `islands: []` to show only the standalone elements. Keep
at least one island or standalone element visible.

The default `capsule` leaves a top margin. A [notch](../config/examples/notch.yaml)
meets the top edge. Try `shape: notch` with `bar.top` set to `0`. See
[styling](styling.md) for padding, colours, typography and live rules.

The bar reserves 54 logical pixels by default. Opening a panel keeps the
same reservation. On narrow screens Pleat shifts the centre group, then
reduces gaps and finally scales the row. Unavailable widgets and empty
islands take no space. Check `layout` in `pleat status --json` for bounds and
scale. Moving a widget keeps its open panel and current reading.

## Show activities around the clock

Try the [dynamic island layout that came with your copy](#preview-a-layout)
or start with the clock, player and timers below.
Each activity uses a widget ID. You can leave its regular button off the
bar or keep both. The button and the activity share one widget. You can
also [add your own activity](widgets.md#add-an-island-activity) in YAML or QML.

```yaml
bar:
  clock:
    interactions:
      left: "popup:calendar"
      middle: "popup:timer"
      right: "popup:stopwatch"

islands:
  - id: now
    position: center
    padding: 0
    widgets: [bar.clock]
    dynamic:
      activities: [media, timer, stopwatch]
```

Click the time for Calendar, middle-click for Timer or right-click for
Stopwatch. All three bindings work independently of the activities.
The dynamic clock skips the date tooltip. The plain clock keeps it.

The first activity appears to the left of the clock. Click it to open
its panel. If the activity has a shortcut, it appears on the right.
The clock stays centred as the island grows or shrinks.

Start a timer while music plays. The countdown takes the place of the
pause button. Start the stopwatch too, then use the [stack button](#switch-activities)
to choose which reading stays beside the clock.

![The clock with a waveform and pause button, then a countdown, then a stack button for the waiting stopwatch](images/island-activities.webp)

Run `pleat widgets` to see which indicators your copy includes. The
[full example](../config/examples/dynamic-island.yaml) also shows how
to add `recording`, `microphone` and `camera` to the list.

| Activity | Left | Right |
| --- | --- | --- |
| Screen recording | Red dot and elapsed time | Stop recording |
| Microphone | Mic and input waveform | Mute or unmute one mic, or manage several |
| Camera | Green video camera | None |
| Media | Waveform | Pause or play |
| Timer | Countdown | Pause or resume |
| Stopwatch | Elapsed time | Pause or resume |

Place the clock alone in the centre lane to leave room for expanded
readings. By default, other centre islands stay in place when you open
a panel (`neighbors: fixed`).

Set `neighbors: push` under `dynamic` to let the clock move nearby
centre islands aside while a panel is open. They return when it closes.
Left and right islands stay put. Starting a timer, playing music or
adjusting the volume leaves the neighbours in place.

```yaml
    dynamic:
      activities: [media, timer, stopwatch]
      neighbors: push
```

With reduced motion, Pleat keeps the neighbours fixed. If the panel
cannot fit, it opens below the clock.

When space runs out, the clock shows a small icon for each activity that
cannot fit beside it. Click an icon to open its controls. If more than two
activities need icons, click `+N` to see the rest. A screen recording
always keeps its red dot.

Start a second activity and it replaces the shortcut. If you're pointing
at the shortcut or it has keyboard focus, Pleat waits until you move away.

Bind `pleat focus-island` to a compositor shortcut to focus the first
visible reading without opening a panel. Use Tab to move between
controls and Escape to return to your application.

Middle-click either reading or focus it and press Space to run its
shortcut. Press Enter to open its panel.

### Screen recording

Add `recording` to `dynamic.activities` to follow screen recordings started
by Omarchy. Pleat reads the recorder PID from
`$XDG_RUNTIME_DIR/omarchy-screenrecord-pid`. The timer starts when Omarchy
publishes that file and keeps its place across Pleat restarts.

Click the red square to stop immediately. If another activity occupies
the shortcut, click the elapsed time and choose **Stop recording**.
The panel shows the capture size when the recorder supplies it.
Omarchy saves the video and sends its usual notification.

### Microphone

Add `microphone` to `dynamic.activities` to see when an app uses a PipeWire
microphone. The bars follow the sound level. If neither the input nor any
app stream has left and right channels, Pleat shows `N/A` in place of the
waveform. You can still see which apps use the mic and mute it.
The mic stays visible while muted and disappears when the last app stops
using the input. If the island fills up, look for the mic beside the time
or above the `+N` count.

Click the mic to see the input and the apps using it. Muting the input
affects every app using that microphone. When several microphones are in
use, the waveform follows the loudest one and the panel gives each its
own mute button. Pleat keeps recent peak levels in memory and saves no
audio.

### Camera

Add `camera` to `dynamic.activities` to show a green camera while an app
uses a PipeWire camera. Click it to see the device and the apps using it.
Pleat reads link metadata and never opens the camera. Apps that open
V4L2 devices directly bypass PipeWire and won't appear here.

### Switch activities

When a third activity starts, a stack button appears beside the island.
Click it to see the live readings and choose what to show on the right.
For example, if Media and Timer are visible, you can switch Timer to
Stopwatch. The timer keeps counting down and Media stays on the left.

Right-click either reading to switch that side. This also works on narrow
bars where the button won't fit. With a reading focused, press Down to
open the list. Use the arrow keys and Enter to choose, or Escape to cancel.

At startup, list order decides which activities appear first. Reordering
the list keeps the current pair. When a place opens up, the next waiting
activity fills it. An activity you opened from its reading keeps its
place until you close the panel.

To show at most one activity from each group, give each side a list.
With the example below, Timer and Stopwatch share a place. The stack
button appears beside their reading and switches only between them.
When only one group is active, its reading appears on the left with
its shortcut on the right.

```yaml
dynamic:
  appearance: joined
  activities:
    left: [timer, stopwatch]
    right: [media]
```

Use each ID once. You can omit either side. Run `pleat status --json` and
look under `activities` for each side's widget, the shortcut and any
waiting IDs.

Run `pleat widgets` to see which activities appear to the left or right
of the clock. In `pleat widgets --json`, an activity without a bar button
has `"activity": true` and `"placed": false`.

Keep `bar.clock` alone in a centre island. Both `capsule` and `notch` work.
The island uses the compact, joined layout. On narrow screens the clock
stays small to leave room for other controls. Remove `dynamic` to restore
the plain clock.

### Open the player

Click the waveform to open the player. Middle-click it to pause or
resume playback. With the waveform focused, press Enter to open the
player or Space to pause or resume. Press Escape to close the player.

During playback the waveform picks up colour from the cover art. Pleat
can load the image from the player's local file or HTTPS link. Set
`widgets.media.active_color` or `widgets.media.popup.accent` to give the
waveform a fixed colour.

With several players open, click the app name beside the clock to switch
players. In a narrow island, click the app icon. When only one player is
available and the picker is hidden, clicking the name closes the island.

Click the artwork to bring the app forward if it supports that action.
Click the duration on the right to switch between total and remaining time.

To open the player from the time even when playback is paused, set
`bar.clock.interactions.left` to `"popup:media"`.

For playback alone, use `activities: [media]`. The widget icon stands in
for missing artwork. If you also place Media in another island, its button
opens the [Media panel](#control-playback) with the same player selection.

Media, Timer, Stopwatch and Calendar share one fold-down panel. Click
another reading or use a clock shortcut to switch. A scaled bar, a
transparent island, a custom QML panel or too little room for a 240 px
panel opens the controls in a separate popup below the clock.

### Show volume, brightness and Night Light

Add `feedback: [audio, brightness, night-light]` under `dynamic` to show
feedback in the island. Use the IDs of widgets already in the bar.
“Night Light on” or “Night Light off” briefly replaces the time when the
state changes, including scheduled changes. Adjusting the warmth while
it stays on leaves the island alone.

Scroll over a bar icon, right-click the speaker or use a Pleat shortcut
to show the meter. Adjustments inside the Audio and Brightness panels
stay in the panel.
Automatic brightness changes leave the island alone.

Each adjustment restarts the 1.5 second timer. Override it with
`feedback_ms` (1–60000). The player stays open and its controls stay put.
Leave out `feedback` to disable these popups.

#### Keep Omarchy’s hardware keys

While Omarchy Shell is running, run `pleat integration enable omarchy-osd`.
If you enabled the plugin with an older version of Pleat, run the same
command to upgrade it, then run `omarchy-restart-shell` once. Omarchy
can keep the old plugin in memory after a rescan.

The plugin follows the last bar you started on that display. You can
switch worktrees without reinstalling the plugin or restarting Omarchy.
With audio feedback enabled, run `omarchy-osd -i volume-high -p 47` to
check that the island shows 47% without changing the volume.

Omarchy still handles each keypress, including repeat and fine adjustments.
With audio feedback enabled, the microphone key briefly replaces the time
with “Mic muted” or “Mic on”. Omarchy controls the microphone LED and
shows a warning if no microphone is available.

At zero speaker volume, Omarchy sends the same icon for silence and mute,
so Pleat shows `0%`. Keyboard backlight and media messages stay in Omarchy.

If you stop that bar or the island can't show the meter, Omarchy shows
its usual overlay. Run `pleat integration disable omarchy-osd` from any
copy to restore the built-in overlay and remove
`~/.config/omarchy/plugins/pleat.osd`.

#### Bind keys directly to Pleat

If you want Pleat to adjust the levels itself, replace the corresponding
desktop bindings with these commands. Skip this step if you enabled the
Omarchy integration. Running both handlers can change the level twice and
show two meters. Enable key repeat for level changes only.

| Key | Command |
| --- | --- |
| Volume up | `pleat volume-up` |
| Volume down | `pleat volume-down` |
| Speaker mute | `pleat toggle-mute` |
| Brightness up | `pleat brightness-up` |
| Brightness down | `pleat brightness-down` |

The matching widget must be on the running bar. If you launched a checkout
with `./pleat`, use the absolute path to that checkout's `pleat` in your
bindings. The installed command controls a separate instance.

### Timer completions

When a timer in `activities` finishes, the island shows “Timer finished”
for three seconds, even if the timer was waiting in the stack. The
message appears below the clock or below the controls of an open
fold-down panel. You can still adjust volume or brightness and see both
readings. Pleat skips the message while a separate popup is open or
the island is too narrow.

If several timers finish together, their messages appear in order.
Restarting a timer clears its message. Set `completion_ms` under
`dynamic` to change the duration in milliseconds, up to 60000.
Set it to `0` to keep only the desktop notification.

## Workspaces

Set `bar.workspaces` in your layout. Save the file to try another marker
style or change how many workspaces appear.

```yaml
bar:
  workspaces:
    indicator: frame
    visibility: fixed
    count: 5
    show_occupancy: true
    urgent_color: orange
    scroll: true
    preview: windows
```

| Visibility | Workspaces shown |
| --- | --- |
| `fixed` (default) | Five slots plus the current workspace and any occupied workspaces on this monitor. Set `count: 10` for ten slots, or choose a number from 1 to 30. |
| `occupied` | The current workspace and those with windows on this monitor. |
| `dynamic` | The occupied workspaces and one empty destination. If the current workspace is empty, it fills that role. |

Fixed slots follow the active group of ten. For example, workspace 12
shows slots 11 to 15 with the default count. Counts above ten use groups
of that size. The strip skips special workspaces.

Choose `numbers` (default), `frame`, `underline`, `kanji`, `roman` or
`custom` for text markers. Use `dots`, `bars`, `pills` or `aurora` for
compact markers. Text markers accept individual labels by workspace ID.
A label can be a short name, a glyph or a system icon with the `app:`
prefix. Unlabelled slots in `custom` show their numbers.

```yaml
bar:
  workspaces:
    indicator: custom
    labels:
      1: "app:firefox"
      2: Code
      3: ""
```

Set `show_occupancy: false` to keep empty markers at full brightness,
`scroll: false` to disable scrolling between workspaces or `preview: none`
to hide window titles. Set `bar.workspaces.trackpad_speed` to override
the [shared two-finger speed](#adjust-two-finger-scrolling) for the strip
and its window list.

## Clock and time tools

The [bundled layout](../config/pleat.yaml) keeps the time in the centre.
Click it to open Calendar. Hover to see the date. To use the clock as a
shortcut without adding more icons, bind a click to another widget's ID.

```yaml
bar:
  clock:
    format: "HH:mm"
    interactions:
      left: "popup:calendar"
      middle: "popup:timer"
islands: [{widgets: [audio, battery]}]
```

With no bindings, a click on `bar.clock` opens its own time and date panel.
You can place `bar.clock` anywhere in an island. The standalone `clock`
widget replaces the automatic centre clock and takes its settings from
`widgets.clock`. Both support [Qt date and time formats](https://doc.qt.io/qt-6/qml-qtqml-qt.html#formatDateTime-method).
Try `"h:mm AP"` for a 12-hour clock, `"HH:mm:ss"` for seconds or
`"ddd d MMM · HH:mm"` to include the date. Changing `format` takes
precedence over a saved 12-hour or 24-hour choice. Set `date_format`
to change the date in the panel and the hover tooltip.

The default right-click binding is `action`, which switches between
12-hour and 24-hour time. If you open Calendar from a clock, Calendar
uses that clock's time zone. A separate Calendar uses the system zone.

Click the selected date above the month to copy it.
Hover over the date or focus it with Tab to reveal the copy icon. When you
open Calendar from a clock, the globe opens the time zone picker.
After selecting another date, choose **Today** beside the month arrows
to return to the current date.

To see a running timer or stopwatch in the bar, place its widget in
an island. This [example](../config/examples/time.yaml) groups all five
controls. You can split them across islands or leave any of them out.

```yaml
islands:
  - id: time
    position: center
    widgets: [calendar, bar.clock]
  - id: tools
    widgets: [timer, stopwatch, world-clock]
widgets:
  calendar:
    format: "ddd d"
    date_format: "yyyy-MM-dd"
    week_start: sunday
  world-clock:
    cities: [Europe/London, America/New_York, Asia/Tokyo]
```

Calendar starts the week on Monday by default. World Clock uses time zone
IDs from `/usr/share/zoneinfo/zone.tab`. The `cities` list sets the initial
selection. Changing the list resets the saved cities, their order and
the home city. See [World clock](usage.md#world-clock) for controls.

## Weather

Add `weather` to an island and [choose a city](usage.md#weather) in
the panel. To set a default location, give the widget a label and
coordinates.

```yaml
islands:
  - id: forecast
    position: right
    widgets: [weather]
widgets:
  weather:
    label: Johannesburg
    location: {latitude: -26.2, longitude: 28.04}
```

Pleat saves the last selection and up to five recent cities locally.
Changing the configured coordinates resets the selection.

City searches send the name you type to [Open-Meteo](https://open-meteo.com/en/docs/geocoding-api)
after two characters. Location data comes from [GeoNames](https://www.geonames.org/).
Once you choose or configure a location, Pleat sends its coordinates to
[Open-Meteo](https://open-meteo.com/en/docs) every ten minutes for the forecast.

For rain notices, add the widget ID to the clock island's
`dynamic.feedback` list. Leave the weather button in its own island.
The [weather example](../config/examples/weather.yaml) shows both.
To try it with Johannesburg, [preview the weather layout](#preview-a-layout).

When it's dry and the next half hour includes at least 0.1 mm of rain
in a 15-minute interval, Pleat shows a notice under the clock for six
seconds. Click it to [inspect the forecast](usage.md#weather).
Pleat limits notices to one per hour per widget while the bar runs.
Setting `completion_ms: 0` also turns off rain notices.

## Resource monitors

The default layout uses `resources` for CPU, RAM and GPU together.
Add `resources` to an existing island to get the same controls.
Use `cpu`, `ram` or `gpu` for individual percentages anywhere on the bar.

This layout groups CPU and RAM on the right and puts GPU on the left.

```yaml
islands:
  - position: left
    widgets: [gpu]
  - position: right
    widgets: [resources]
widgets:
  resources:
    metrics: [cpu, ram]
```

List each metric once, in display order. Changing this list resets the
saved grouping for that widget. The [gear menu](usage.md#resource-monitors)
lets you split and regroup the listed resources within their island.

For the launcher, install `btop` and either `omarchy-launch-tui` or
`xdg-terminal-exec`. To choose your own command, set
`monitor: [foot, btop]` under the widget. The button and right-click
shortcut both run that command.

Pleat reads Linux CPU and memory counters and uses the primary supported
graphics card. AMD readings come from the driver, Intel i915 activity is
an estimate and NVIDIA readings require `nvidia-smi`.

## Widget definitions and overrides

The [bundled definitions](../config/widgets/) supply each widget's icon,
actions and default settings. To change just the speaker size, add
`audio` under the top-level `widgets` key in your layout.

```yaml
widgets:
  audio:
    size: 20
```

Keep the existing entries under that key. The `widgets` list inside an
island controls placement. An override alone won't put Audio on the bar.

To [write a new widget](widgets.md), save its definition in a `widgets/`
directory beside your layout. Run `pleat widgets` to see where widgets
appear in the layout. Use `pleat widget show <id>` with the definition ID
to find its file, or `pleat widgets --json` for all catalogue paths.

Set `reduced_motion: true` at the top level to fade panels in place.
See [Use the bar](usage.md) for clicks, scrolling and keyboard controls.

### Adjust two-finger scrolling

Set `trackpad_speed` at the top of the layout for all scrollable panels,
including notifications, Wi-Fi, Bluetooth and audio device lists. The default
is `2`. Use `1` for one-to-one movement or a larger number for faster scrolling.
The multiplier must be positive. Mouse wheel speed and adjustments to values
such as volume and brightness stay the same.

An individual widget can override the shared speed. This example keeps
notifications at twice the reported distance and slows other panels down.

```yaml
trackpad_speed: 1.5
widgets:
  notifications:
    trackpad_speed: 2
```

### Review notifications

Add `notifications` to an island in a personal layout. The bundled layouts
include it already. The bell appears when Omarchy Shell responds. Right-click
to toggle Do Not Disturb. The bell changes to a crossed-out bell when it's on.

A dot on the bell means there are new notifications, even with Do Not
Disturb on. Left-click to see up to 20 recent notifications, newest first.
Opening the panel clears the bell dot. Dots beside new titles stay until
you close the panel. Pleat counts messages that arrive while the panel
is open as seen once the list loads them.

A chevron marks messages with more text. Click one to expand or collapse
it, or tab into the list, use the arrow keys and press Enter.

Drag a card about a third of the way left or right, give it a quick flick,
or press Delete on the focused card to hide it from Recent. This hides the
card in this widget for the current Pleat session. Omarchy's live popups
and history stay untouched. **Clear all** hides every card in Recent at
once. Choose **Undo** within five seconds to bring back just that batch,
even if you closed and reopened the panel.

The bell with an × (**Dismiss popups**) appears when Omarchy reports
visible popups, including transient ones. Older plugins without
a popup count use the saved live list. Dismissing popups leaves history intact.
Omarchy decides which messages to save.

Pleat watches `~/.local/state/omarchy/notifications/` for changes to the
current lists or older per-message files. To remember what you have seen
across restarts, it saves the latest timestamp and the notification IDs
that share it. Message text stays out of that record and `pleat status`.
Use the original popup for app actions.

### Control playback

Add `media` to an island in a personal layout. The bundled layouts include
it already. The icon appears when a player connects through MPRIS and
takes the accent colour during playback. For a fixed-width track title
beside the icon, set `widgets.media.show_label` to `true`.

Hover over a shortened title to read it in full. Click the cover to bring
the player forward if it supports that action. Pleat loads artwork from
local files or HTTPS links supplied by the player.

Hover over the timeline to preview a time. Drag to seek and release to
commit. Hold Shift while dragging for finer control. With the timeline
focused, the left and right arrow keys move five seconds at a time.
Click the time on the right to switch between time remaining and total
duration. Click the speed between the times to change it.

If you can seek but the player has no previous or next track controls,
the buttons beside Play jump ten seconds back or forward. Shuffle, repeat
and playback speed appear only when the player supports them. Repeat
cycles through all tracks, one track and off.

With several players open, click the player name to choose one. The choice
lasts until that player disconnects, you select **Automatic**, or Pleat
restarts. Automatic favours a playing app and remembers the last one you
paused when nothing else is playing.

With Sonora selected, click the queue icon in the island or the Media
popup to see **Up next**. The icon appears when Pleat can read
`sonora queue --json`. You can pause or resume playback from the queue.

Drag a track to the right to play it next, or to the left to remove it.
Drag the handle to reorder tracks. The first time you open an editable
queue, the first track slides aside to reveal the trash icon, then returns.
With the queue focused, use ↑ and ↓ to select a track, Ctrl+↑ or Ctrl+↓
to move it, and Delete to remove it. Press Escape to return to the player.

You can remove several tracks in a row. Click **Undo** within 3.5 seconds
of the last removal to restore them all. Reordering pauses until you undo
the removals or Sonora saves them. A remote queue may be read-only.

To change either direction, override these defaults in your layout.

```yaml
widgets:
  media:
    queue:
      swipe_left: remove
      swipe_right: play_next
```

Each direction accepts `remove`, `play_next`, `play_last` or `none`.
Use `none` to disable a direction. Pleat skips moves that would leave
the track in place. It also disables `play_last` when Sonora returns
only part of the queue.

#### Replay the queue swipe hint

Stop any running copies of Pleat before editing the file. Use `pleat stop`
for the installed bar or `./pleat stop` from a checkout. Check whether
you've seen the hint, then reset just that preference.

```sh
case "${XDG_STATE_HOME:-}" in
    /*) state="$XDG_STATE_HOME" ;;
    *)  state="$HOME/.local/state" ;;
esac
hints="$state/pleat/media-queue.ini"
grep '^swipeSeen=' "$hints"
sed -i 's/^swipeSeen=true$/swipeSeen=false/' "$hints"
```

Restart the same copy. Open an editable Sonora queue with at least
one upcoming track. The hint needs animations enabled and a swipe
direction set to `remove`.

### Adjust brightness

Drag the slider or click **Min**, **25%**, **50%**, **75%** or **Max**.
For an exact value, click the percentage next to Display, type a number
and press Enter. Escape cancels the edit. Pleat rounds to a level the
display supports and keeps the backlight above zero.

Scroll over the bar icon or slider, or use the arrow keys on the slider.
Hold Shift for smaller steps or a finer drag.

Click the keyboard icon to switch the backlight off or restore its last
level. Keyboards with up to four levels above Off show a button for each
level. Other keyboards get a slider.

Open the gear in Brightness to set up automation. Both options start off.

- **Remember brightness** saves separate display levels for battery and
  AC power. Click the percentage or **Set** beside either source, type
  a value from 1 to 100 and press Enter. Escape cancels the edit. The
  active source changes the display immediately. The other level takes
  effect when you switch power sources. Pleat keeps learning from manual
  adjustments.
- **Dim when idle** lowers the display to 10% after 1, 2, 5 or 10 minutes.
  A dimmer screen stays as it is. Activity restores the previous level
  unless you changed it while idle. Apps that inhibit idle prevent dimming.

Pleat controls Linux backlights listed by `brightnessctl -m -l`. External
monitors that require DDC/CI are outside this widget's scope. Missing
controls disappear. If neither backlight is available, the widget hides.

With multiple display drivers, Pleat asks `omarchy-hw-display` for a
preference and falls back to the first backlight by name. For the keyboard
it picks the first LED with `kbd_backlight` in its name. To pin either one,
use the exact name from the first column of `brightnessctl -m -l`.

```yaml
widgets:
  brightness:
    display_device: intel_backlight
    keyboard_device: "dell::kbd_backlight"
    show_label: true
```

A pinned control stays hidden if that device is absent. `show_label`
adds a fixed-width percentage beside the bar icon.

## Recover from an edit

If `pleat status` shows an error, check the file it names. Fix the
setting or restore the missing file and save. A failed edit leaves the
revision unchanged. If just one widget dims, check its status command and
[expected response](widgets.md#read-status).

For very large layouts, `check` can succeed while launch exceeds the
system's environment limit. The launch error reports the size of
`PLEAT_SNAPSHOT`. Remove repeated rules or reduce the inherited environment.

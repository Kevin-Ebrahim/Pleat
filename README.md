# Pleat

Pleat is a configurable status bar framework for Hyprland. We're designing it
for Omarchy first, with support for other Arch Linux setups running Hyprland.

**Native prototype.** Pleat runs as a standalone Quickshell process on
one screen. Try the [default islands](config/pleat.yaml), [split controls](examples/split.yaml),
[centred notch](examples/notch.yaml) or [individual pills](examples/pills.yaml).

## Run the native bar

Build the CLI with stable Rust and Cargo. The bar runs on Hyprland with
Quickshell 0.3.2, Qt 6.9 or newer, PipeWire and WirePlumber.
NetworkManager and UPower supply the network and battery indicators.

```sh
cargo build --release --locked
./pleat check
./pleat widgets
./pleat start
./pleat status
./pleat stop
```

The checkout launcher runs `target/release/pleat`. Rebuild after changing
Rust code. YAML and QML edits require no rebuild.

Use `./pleat` to run in the foreground and see logs. By default Pleat reserves
54 logical pixels at the top, below an existing bar such as Shibumi. Opening
a panel leaves the reserved space unchanged. Stopping Pleat targets this
checkout alone. Nothing is installed or added to autostart.

- Click a workspace number to switch. The clock stays centred.
- Click the battery percentage to see charge, remaining energy, capacity
  and health when available. While charging or discharging, Pleat shows
  power in watts and an estimated time to full or empty. It uses UPower's
  estimate first, then the current energy and rate if available.
- Choose a power profile in the Battery panel. Only profiles reported by
  `powerprofilesctl` appear. On Omarchy the choice is remembered separately
  for AC and battery power. Elsewhere Pleat calls `powerprofilesctl set`.
  Battery information still works without a profile service.
- Click the speaker to open Audio. Drag a meter, click a channel icon to
  mute it, or click a device name to choose another available device.
  Scroll over the speaker for volume or right-click to mute.
- Left-click Night Light to run Omarchy's toggle. Right-click to open
  the switch and temperature slider. Scroll up on the icon for warmer
  light, down for cooler. The slider covers 2500–5500 K in 100 K steps.
  Omarchy's toggle restores its own default when switched back on.
  Temperature changes use Hyprsunset and affect the actual display.
  On other setups, remove `night-light` or replace its commands.
- The icon for the open panel stays highlighted. Use the same button
  again to close it, click the close button, press Escape while the panel
  has focus, or click outside on Hyprland.

### Configure the prototype

Pleat reads [config/pleat.yaml](config/pleat.yaml) by default. A personal
`~/.config/pleat/pleat.yaml` takes precedence at startup. Pass
`--config path/to/pleat.yaml` to select another file for a run or check.

**Save to reload.** Try changing `night-light.active_color` under `widgets`
while Night Light is active. Changes to the layout, placed widget definitions
and Omarchy palette apply automatically. A bad save keeps the previous bar
running. Fix the error and save again. Use `./pleat status` to see the active
path, revision and last error. `./pleat reload` requests a fresh check of the
running bar's file. Use `./pleat check` to validate a file without applying it.

Set `reduced_motion: true` at the top level to fade
panels in and out. The theme reads Omarchy's current
`colors.toml` when available. Override `paper`, `ink`, `muted`, `line`,
`accent` or `font` inside `theme`. Quote hex colours in YAML.

### Arrange the bar

Each island holds an ordered list of widgets. Place as many islands as
you need at `left`, `center` or `right` (default). Islands at the same
position appear left to right in file order. For example, this layout
keeps workspaces and time in their usual places and splits the controls
on the right into two groups.

```yaml
bar:
  gap: 8
islands:
  - id: controls
    position: right
    widgets: [night-light, audio]
  - id: status
    position: right
    gap: 4
    widgets: [network, battery]
```

- Use `bar.gap` between islands and each island's `gap` between its widgets.
  Set `padding` for space inside the ends of an island.
- By default, workspaces sit on the left and the clock sits in the centre.
  Move either into a group with `widgets: [bar.workspaces, bar.clock, audio]`.
  Use each ID once. The `bar.` prefix keeps your own widgets named `clock`
  or `workspaces` available.
- To hide the standalone clock, set `bar.clock.visible` to `false`.
  Workspaces support the same setting. Use `islands: []` to keep only
  the standalone elements.
- Use `shape: notch` to attach an island to the top edge. Set `bar.top: 0`
  for a compact cutout. The default `capsule` leaves the top margin clear.
  See the [notch layout](examples/notch.yaml) for workspace dots and
  an icon-only battery.

The centre group stays centred until it would collide with a neighbour.
Pleat then shifts it just enough to fit, reduces gaps and finally scales
the row if necessary. An unavailable widget takes no space. Empty islands
disappear. Moving a widget between groups keeps its provider and open
popup alive. `./pleat status` reports the visible islands, their bounds
and the applied scale under `layout`.

### Style the bar

Widget definitions supply the initial values. Pleat applies shared
`defaults`, then island `defaults`, then individual `widgets` entries.
This example makes most status icons slightly quieter, keeps Audio at
full opacity and highlights a low battery while discharging.

```yaml
defaults:
  size: 18
  opacity: 0.8
widgets:
  audio:
    opacity: 1
  battery:
    rules:
      - when: {discharging: true, percent: {lte: 20}}
        set: {color: orange}
  night-light:
    active_color: "#ffb47f"
    popup: {width: 340, duration: 320}
    slider: {step: 250}
```

See the [styling guide](docs/styling.md) for reusable styles, gradients,
spacing, typography, states and popup palettes. [Pills](examples/pills.yaml)
is a complete layout you can validate with `./pleat check --config examples/pills.yaml`.

### Add a widget

1. Put a file such as `widgets/reading.yaml` beside your layout file, using
   [Night Light](config/widgets/night-light.yaml) as a working example.
   Your definitions take precedence over the shipped files.
2. Run `./pleat widgets` to see placed and available widgets. Use
   `./pleat widgets --json` for the resolved settings, file paths and
   errors. Both commands inspect the files without running widget commands.
3. Insert `reading` in the island's widget list and save. The filename
   supplies the ID. No registry or QML change is needed.

```yaml
label: Reading
icon: "󰂺"
fallback: R
action: [notify-send, "Time to read"]
```

Commands are argument lists. Only use widget definitions you trust.
For a toggle, add a `status` command that prints JSON such as
`{"enabled": true}`. Pleat queries it on launch, after the action, and
every `interval` seconds (default 30). Status checks time out after three
seconds and actions after five. A failed widget dims, and `./pleat status`
reports its ID and failure state.

Custom widgets support the same [styles](docs/styling.md) as built-ins.
Use `widgets.<id>` for individual styles, `icon`,
`active_icon`, `fallback` and `label`. A missing `active_icon` reuses
`icon`. Command widgets can also override their commands.

### Fonts and icons

Set `icon` and optionally `active_icon` in a widget definition or override
them under `widgets` in your layout. Both the bar and standard toggle panel
use the same choices. This layout override replaces Night Light's sun
and moon with two local images.

```yaml
widgets:
  night-light:
    icon: "./icons/day.svg"
    active_icon: "./icons/night.svg"
    fallback: NL
    size: 20
```

| Example | What Pleat draws |
| --- | --- |
| `icon: "󰖔"` | A glyph in `theme.font`. The default `system` follows the machine's monospace font, including Omarchy's Nerd Font. |
| `icon: "app:spotify-client"` | The desktop entry's icon or a system icon of that name. The `.desktop` suffix is optional. |
| `icon: "./icons/day.svg"` | A local SVG or PNG, relative to **the YAML file that names it**. Absolute paths also work. |

Keep your icons beside the YAML in Git to share them. For instance, an
icon in `icons/day.svg` next to `pleat.yaml` is `../icons/day.svg` from
`widgets/night-light.yaml`. SVG support requires Qt's SVG image plugin
(`qt6-svg` on Arch). Glyphs follow `color` and `active_color`. Images keep
their own colours and aspect ratio. Omarchy's themed app icons take
precedence over Qt's system lookup. Replacing a local image or redrawing
the Omarchy icon set updates the open bar and panel.

Pleat tries the layout override, then the widget definition. If the active
icon is unavailable, it tries the normal icon. Built-in providers can still
show their live status symbol, such as the speaker volume. The last resort
is the widget's `fallback` text or `?`. A missing file or unknown app can
therefore travel to another machine without breaking the layout.

Use `./pleat widgets --json` to inspect the configured names and resolved
`settings.icons` choices. `./pleat status` reports each widget's displayed
`icon`, including any fallback.

### Give a widget a popup

Add `popup: {}` to a toggle definition to get a panel with a switch.
The panel shares Audio's motion, placement and close behaviour. Override
individual fields in your layout without copying the rest of the definition.

Switching between open panels keeps the surface in place and blends the
controls over 200 ms. Click again to change direction or press Escape to
dismiss. Reduced motion keeps both views still during the fade. Set the
destination widget’s `popup.duration` to `0` for an instant switch.

| Setting | Values |
| --- | --- |
| `interactions.left`, `.right`, `.middle` | `action`, `popup` or `none` |
| `interactions.scroll` | `adjust` or `none` |
| `popup.width` | 240–800 logical pixels, default 322 |
| `popup.height` | 120–900 logical pixels, fits content by default |
| `popup.duration` | 0–1000 ms to unfold, default 285. Closing scales with it. |

By default a command widget runs its action on left-click and opens
its panel on right-click. A widget with only a panel opens on left-click.
Audio uses left-click for its panel and right-click for mute. Pleat checks
each binding against the widget's available controls.

For a slider, return an extra numeric field alongside `enabled` from
`status`. For example, Night Light reads `{"enabled":true,"temperature":4000}`.
Its [definition](config/widgets/night-light.yaml) also supplies the gradient
and endpoint labels. The essentials for this slider are

```yaml
popup: {}
slider:
  field: temperature
  label: Temperature
  unit: K
  min: 2500
  max: 5500
  step: 100
  reverse_scroll: true
  set: [hyprctl, hyprsunset, temperature, "{value}"]
```

Use integer limits and a positive step that divides the range. Pleat
replaces the standalone `"{value}"` argument with the chosen number.
A `null` reading disables adjustments until a number is available. A
slider also enables scroll on the bar icon by default.

### Add a selection to a widget

Use `selection` to give a command widget the same single-choice control as
the power profile picker. Click a row or use Tab to focus the list, the
arrow keys to move and Enter or Space to confirm. The indicator follows
the value returned by the status command.

For example, if your `reader` command reports `{"mode":"quiet"}` as JSON,
this definition opens the selector on left-click.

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

Option keys are strings passed as a single argument to `set`. The labels
are for display. Return `null` for the field to disable selection. A
selection creates a popup automatically. If you also define a toggle
or slider, include its usual `enabled` boolean in the status response.

### Provide a custom panel

For a specialised view, set `popup.qml` to a trusted local QML file.
See [custom panels](docs/technology.md#custom-panels) for the interface.
The examples under Configuration roadmap describe longer-term plans.

## Compare the original browser studies

Open the [interactive study](docs/visuals/index.html) in a browser. It runs
offline with sample data. Its controls only affect the preview.

- **Islands** keeps numbered workspaces on the left and the exact battery
  percentage on the right, with the clock centred independently.
- **Notch** groups workspace indicators, time and essential controls in a
  single cutout along the top edge.
- **Pills** puts five workspace marks in one capsule. The longer mark shows
  the active workspace. Wi-Fi, audio and battery each have their own pill.

Press `1`, `2` or `3` to change layouts. Click the speaker to compare how
Audio opens. In Islands and Notch the panel unfolds from the speaker, which
becomes the close button. In Pills the speaker stays put and the panel opens
below it. With reduced motion enabled, all three layouts keep the speaker
in place and fade the panel in and out.

The study starts with **System**. It uses the browser's monospace font and
the same status glyphs as Omarchy. If a glyph is missing, the study uses an
embedded outline icon. Switch styles while Audio is open to compare them
without losing the volume or device selection.

| Key | Style | Typeface | Icons |
| --- | --- | --- | --- |
| `0` | System | System monospace | Omarchy's Nerd Font glyphs |
| `4` | Line | Adwaita Sans | Fine, rounded outlines |
| `5` | Solid | Noto Sans | Filled shapes with heavier strokes |
| `6` | Mono | Iosevka | Stepped edges and square details |

Try dragging the output slider in System, then switch from Laptop speakers
to Headphones. The icon follows the volume level, device and mute state.

Press `A` to toggle Audio instantly, or change layouts with the panel open.
`T` switches between Crimson Sun and Catppuccin Latte, `H` hides or shows
the study controls, and Escape closes the panel.

## How widgets unfold

In the native bar, each popup unfolds from its icon. The icons and their
click targets stay in place as panels open, switch and close. For example,
click the speaker and scroll without moving the pointer to adjust volume.

Any group can behave this way. Widgets can share an island, sit in separate
pills or form a notch attached to the screen edge. Each island can respond
independently to events, such as a recording starting or a song changing.

Motion should feel fluid, with a little stretch when elements separate and
reconnect. Aim for smooth interaction and low idle power use on a laptop.

## Widget design goals

Built-in and custom widgets use the same plugin system. A simple toggle
needs only a definition that names its icon, state source and action.
Authors can add a custom interface or a separate background process as
needed. Pleat handles discovery, placement, shared styling and transitions
in all three cases.

**A practical test is Night Light.** A user should be able to drop in a
custom toggle, place it beside Bluetooth, choose its active colour and change
its click action without editing Pleat's source. When the graphical settings
editor arrives, it should discover that same widget and expose its settings
without the author having to register it again.

Simple actions should take little code. More complex widgets can supply a
custom panel and share controls with an optional Control Centre. Common tasks
belong in the panel, with advanced settings available through external apps.

## Configuration roadmap

Pleat uses **YAML** for user configuration. We plan to support
imports to split larger setups across files. The future graphical editor
will use the same setting definitions and configuration.

This draft shows a right-hand island where each widget splits from the
group and unfolds into its panel. The field names and nesting may change.

```yaml
islands:
  - id: system
    position: right
    shape: capsule
    gap: 6
    widgets:
      - network
      - bluetooth
      - audio
      - battery
    popup:
      style: morph
      behaviour: split
    animations:
      easing: spring
      duration: 280
```

To place an installed Night Light widget beside Bluetooth in this example,
insert `- night-light` after `- bluetooth`. The widget definition supplies
its defaults, so the layout only needs its ID.

### Customisation

- Let the graphical editor preview and edit the same style layers and
  conditions that YAML supports.
- Extend control over content, interactions, motion and popup behaviour.
- Keep one configuration in Git across machines. Detect available hardware,
  allow machine-specific overrides and support switchable profiles.

## Updates and recovery

Users initiate updates through the `pleat` CLI. It should check compatibility,
offer a preview, report problems and support rollback. Keep personal files
separate from the framework and installed widgets so updates preserve them.

Apply valid configuration edits without restarting the bar. If an edit fails
validation, keep the last working configuration active. If a provider stops
responding, identify the affected widget and keep the rest of the bar usable.
The [hybrid widget model](docs/technology.md#hybrid-widget-model) explains
which failures can still affect the whole bar.

## Choosing the toolkit

The [technology comparison](docs/technology.md) explains the choice of
standalone Quickshell and Qt Quick. It records the Wayland tests and what
we still need to measure on Hyprland.

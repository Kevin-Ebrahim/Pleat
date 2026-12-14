# Configure the bar

## Choose the file

Pleat uses the first match at startup.

1. The path you pass with `--config`.
2. `$XDG_CONFIG_HOME/pleat/pleat.yaml`, usually `~/.config/pleat/pleat.yaml`.
3. The [bundled layout](../config/pleat.yaml).

To start a personal layout, copy the bundled file once. The `-n` option
leaves an existing file alone.

```sh
dir="${XDG_CONFIG_HOME:-$HOME/.config}/pleat"
mkdir -p "$dir"
cp -n config/pleat.yaml "$dir/pleat.yaml"
./pleat check --config "$dir/pleat.yaml"
```

Restart Pleat to switch files. A running instance watches its selected file,
placed widget definitions, local assets and the current Omarchy palette.
`./pleat reload` asks it to check that same layout again. Use
`./pleat check --config examples/split.yaml` to check another file without
applying it. Add `--json` to inspect resolved settings and watched paths.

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

The default `capsule` leaves a top margin. A [notch](../examples/notch.yaml)
meets the top edge. Try `shape: notch` with `bar.top` set to `0`. See
[styling](styling.md) for padding, colours, typography and live rules.

The bar reserves 54 logical pixels by default. Opening a panel keeps the
same reservation. On narrow screens Pleat shifts the centre group, then
reduces gaps and finally scales the row. Unavailable widgets and empty
islands take no space. Check `layout` in `./pleat status` for bounds and
scale. Moving a widget keeps its open panel and current reading.

## Show playback around the clock

Try `./pleat --config examples/dynamic-island.yaml` or add the `now` entry
below to your layout. Keep your existing Media widget in its usual place.

```yaml
islands:
  - id: now
    position: center
    padding: 0
    widgets: [bar.clock]
    dynamic:
      mode: compact
      activities: [media]
  - id: system
    widgets: [media, audio]
```

During playback, the clock grows on both sides to show cover art and a
playback indicator. The widget icon stands in for missing artwork. On
narrow screens the clock stays small to leave room for other controls.

Click the clock or artwork to fold the player down from the island,
even when paused. Seek, change tracks or switch players without moving
the clock or side controls. Pausing keeps the player open. Click the
clock, use the close button or press Escape to fold it back up.

The side icon still opens the [Media panel](#control-playback) and shares
the same player selection. The fold-down player uses the island background
and fits the configured popup width into the available space. If the bar
is scaled, the island is transparent, a custom QML panel is configured or
there's too little room for a 240 px player, the clock opens a separate
panel below it.

Use a dedicated centre island containing only `bar.clock`. Both `capsule`
and `notch` work. The only mode currently available is `compact`, the
default. List the IDs of placed `source: media` widgets under `activities`.
The first playing widget wins. If none are playing, clicking opens the
first available one. Remove `dynamic` to restore the plain clock.

For a brief meter beside the time, add `feedback: [audio, brightness]`
under `dynamic`. Use the IDs of widgets already in the bar. The meter
shows output volume, mute or display brightness when you adjust them
through Pleat. Each change restarts the 1.5 second timer. Override it
with `feedback_ms` (1–60000). The player stays open and its controls
stay put. Leave out `feedback` to disable the meter.

## Use the controls

- Click a workspace number to switch workspaces.
- Click the music icon to [control playback](#control-playback). Right-click
  it to play or pause.
- Click Brightness to adjust the display and keyboard backlights. Scroll
  over the bar icon to adjust the display.
- Click the speaker to open Audio. Drag a meter, click a channel icon
  to mute it or click a device name to switch devices. On the bar, scroll
  over the speaker for volume or right-click to mute.
- Click Bluetooth to switch the radio on or off and manage devices.
  On Omarchy with one adapter, Pleat uses `omarchy-bluetooth-power` to
  remember the setting across reboots. The switch can bring the adapter
  back if turning it off removes it from BlueZ. With multiple adapters or
  without the helper, Pleat changes only the displayed adapter via BlueZ.
  If a saved block hides the radio at login, open Bluetooth. When rfkill
  reports a single software-blocked Bluetooth switch, turn on Bluetooth
  to unblock just that switch. Hardware blocks need to be cleared first.
- Click Network to toggle Wi-Fi, join a network or disconnect. Plug in an
  Ethernet cable to see its controls. Each connected adapter shows signal
  strength or link speed and its first local IPv4 address when available.
  Pleat refreshes the address every three seconds while the panel is open.
- Click Battery to see charge, energy, capacity and health. Pleat uses
  UPower's time estimate when available. Otherwise it estimates time to
  full or empty from the remaining energy and power in watts.
- Choose a power profile in Battery. The list comes from `powerprofilesctl`.
  Omarchy remembers separate choices for AC and battery. Elsewhere Pleat
  calls `powerprofilesctl set`. Battery readings work without profiles.
- Left-click Night Light for Omarchy's toggle. Right-click for its panel.
  Scroll up for warmer light and down for cooler light. Hyprsunset changes
  the display temperature in steps of 100 K between 2500 and 5500 K.
  Toggling it back on restores Omarchy's default. Outside Omarchy, remove
  `night-light` from the island or [replace its commands](widgets.md).

Click the highlighted icon again, click the close button or press Escape
while the panel has focus. On Hyprland you can also click outside.
Set `reduced_motion: true` at the top of the layout to fade panels in place.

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

Left-click for up to 20 recent notifications, newest first. A chevron marks
messages with more text. Click one to expand or collapse it, or tab into
the list, use the arrow keys and press Enter.

Drag a card about a third of the way left or right, give it a quick flick,
or press Delete on the focused card to hide it from Recent. This hides the
card in this widget for the current Pleat session. Omarchy's live popups
and history stay untouched. **Clear all** hides every card in Recent at
once. Choose **Undo** within five seconds to bring back just that batch,
even if you closed and reopened the panel.

A dot marks a saved live popup. The bell with an × (**Dismiss popups**) appears when Omarchy
reports visible popups, including transient ones. Older plugins without
a popup count use the saved live list. Dismissing popups leaves history intact.
Omarchy decides which messages to save.

While the panel is open, Pleat reads Omarchy's live and saved messages under
`~/.local/state/omarchy/notifications/`. It supports both the current lists
and the older per-message files. Pleat displays plain text, keeps no separate
archive and leaves message contents out of `pleat status`. Use the original
popup for app actions.

### Control playback

Add `media` to an island in a personal layout. The bundled layouts include
it already. The icon appears when a player connects through MPRIS and
takes the accent colour during playback. For a fixed-width track title
beside the icon, set `widgets.media.show_label` to `true`.

The panel shows the current track, artist and album. It loads cover art
from local files or HTTPS links supplied by the player. Use the previous,
play or pause, and next buttons. Drag the timeline to preview a position
and release to seek. The arrow keys move five seconds at a time when the
timeline has focus. Available controls depend on the player.

With several players open, click the player name to choose one. The choice
lasts until that player disconnects, you select **Automatic**, or Pleat
restarts. Automatic favours a playing app and remembers the last one you
paused when nothing else is playing.

### Adjust brightness

Drag the display slider, use the arrow keys or choose a percentage.
Scrolling changes the display by five percentage points, with finer steps
near the bottom. Pleat keeps the display above zero. Keyboard backlights
with up to four levels above Off get a button for each level. Keyboards
with more levels get a slider.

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

### Connect a Bluetooth device

Bluetooth lists devices on the default adapter, starting with connected
and paired devices. Choose **Scan** to look for nearby devices for up to
20 seconds. New results appear at the end. Choose **Stop**, open a device
or leave the panel to end the scan.

Type in **Search devices** and press Enter on a single match, or click a
device. For a new device, choose **Pair**. Choose **Connect** if the device
doesn't connect automatically. Connected devices show a battery percentage
when available.

**Before pairing a device that needs a PIN or passkey**, make an interactive
Bluetooth agent the default. Omarchy's background `NoInputNoOutput` agent
cannot display a code or ask you to enter or confirm one. Pleat relies on
the default agent for those prompts.

Use **Trust** or **Untrust** to change trust separately. **Disconnect**
keeps the pairing. To remove it, choose **Forget…** and confirm.

### Join a Wi-Fi network

Network opens with saved networks first. New results appear at the end so
the rows stay in place while you browse. Type in **Search Wi-Fi** to filter
the list. Press Enter on a single result or select a row to review it, then
choose **Connect**.

Open and saved networks use NetworkManager directly. For new WPA/WPA2
Personal and WPA3-SAE networks, enter the password in the masked field.
Pleat passes it to NetworkManager. Set up hidden and enterprise networks
in NetworkManager first.

Pleat shows one adapter of each type, preferring connected adapters.
When both are connected, the bar shows Ethernet. A connected link does
not guarantee internet access.

## Recover from an edit

If `./pleat status` shows an error, check the file it names. Fix the
setting or restore the missing file and save. A failed edit leaves the
revision unchanged. If just one widget dims, check its status command and
[expected response](widgets.md#read-status).

For very large layouts, `check` can succeed while launch exceeds the
system's environment limit. The launch error reports the size of
`PLEAT_SNAPSHOT`. Remove repeated rules or reduce the inherited environment.

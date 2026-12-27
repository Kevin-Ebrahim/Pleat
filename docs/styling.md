# Styling Pleat

The [pills layout](../config/examples/pills.yaml) separates the status widgets by
making the island transparent and giving each widget its own surface.
The [default layout](../config/pleat.yaml) keeps them together.

Both layouts follow your Omarchy theme. Switch themes to change the
colours while keeping the widgets in place.

![The pills layout in Retro 82, Catppuccin Latte and Tokyo Night, with the same workspace selected and Night Light on](images/themes.webp)

This smaller layout shares one style across Audio and Battery.
Battery gets a warning colour below 21% while discharging.

```yaml
theme:
  source: omarchy
  palette:
    warning: "#ffa66a"

styles:
  quiet:
    color: muted
    states:
      hover: {color: ink}
      open: {color: paper, background: accent}
    popup:
      background: [paper, "#201f23"]
      radius: 16

islands:
  - widgets: [audio, battery]
    defaults: {style: quiet}

widgets:
  battery:
    rules:
      - when: {discharging: true, percent: {lte: 20}}
        set: {color: warning}
```

Use `pleat widgets --json` to inspect resolved settings. See
[configuration](configuration.md#choose-the-file) to select another file.

## Inheritance

Pleat applies widget styles in this order, with later values winning.

1. The widget definition in `widgets/<id>.yaml`
2. Top-level `defaults`
3. The containing island's `defaults`
4. The layout's `widgets.<id>` override

At each step, `style: quiet` applies the named preset before any direct
settings. Each state and popup inherits individual fields. A new gradient
or list of rules replaces the previous one. Use `rules: []` to clear inherited
rules. Presets contain appearance settings only. Keep commands, icon choices,
gesture bindings and custom QML paths in definitions or individual overrides.

## Colours

Use `paper`, `ink`, `muted`, `line`, `accent`, `transparent`, `red`, `orange`,
`yellow`, `green`, `cyan`, `blue` or `magenta`. The default source follows
Omarchy's current theme and falls back to Pleat's colours when needed.
Set `theme.source: custom` to skip the import. Set `theme.font` to a family
name or use `system` for the machine's monospace font.

Override the five core colours directly under `theme` with quoted
`"#RRGGBB"` values. Use `theme.palette` to add names or override the seven
named hues. Palette entries and style fields also accept `"#AARRGGBB"`
with alpha first. For example, `"#80000000"` is half-transparent black.
Any `background` accepts a single colour or a pair ordered top to bottom.

Battery and Bluetooth share `battery_low` and `battery_critical`. These
follow `yellow` and `red`. If Omarchy supplies grey for either colour,
Pleat uses its own amber or red for that warning. Override either warning
colour in `theme.palette` to change it for both widgets.

## Bar and widgets

Lengths are logical pixels. Use integers except for opacity and letter spacing.

| Where | Settings |
| --- | --- |
| Any surface | `background`, `radius` (0 to 64), `border_color`, `border_width` (0 to 6) |
| `bar` | Surface, `height` (34 to 64), `edge` and `top` (0 to 128), `gap` between islands (default 8) |
| `bar.clock` | Surface, typography, `color`, `padding`, `visible` |
| `bar.workspaces` | Same as clock, plus `active_color`, `urgent_color`, `gap` and [workspace markers and labels](configuration.md#workspaces) |
| Each island | Surface, `shape` (`capsule` or `notch`), `padding` and `gap` between widgets |
| Widget | Surface, typography, `color`, `active_color`, `opacity` (0 to 1), icon `size` (10 to 28), `padding`, icon-to-label `gap` and `show_label` |
| Spacing | Horizontal `padding` and `gap` each accept 0 to 48 |
| Typography | `font` (family name or `system`), `font_size` (9 to 22), `font_weight` (1 to 1000), `letter_spacing` (-1 to 8) |

The bar's surface settings flow to every island. Standalone clock and
workspace surfaces accept their own overrides. When [placed inside an
island](configuration.md#arrange-the-bar), they use its surface and keep
their own content settings. Borderless, solid notches have curved corners
where they meet the screen edge. Set `show_label: false` to hide a widget's
label, such as the battery percentage, while keeping its popup intact.

Bar highlights sit 3 px inside each widget. Islands add no extra padding by
default. Set `padding` on an island to add space at both ends, or on a
widget to adjust the space inside its highlight.

The reserved height is `top + height + 8`.
Widget typography controls the label. Glyphs share its font family and
use `size` for their scale. Image icons retain their own colours.

## States and rules

Use `states` for interaction feedback and `rules` for live provider data.
Both can change `color`, `opacity` and surface fields. They cannot change
spacing, font metrics or icon size, so the pointer stays over the same control.

Pleat applies `active`, then matching rules in order, then `open` or
`hover` (open wins), then `pressed`, then `failed`. Later explicit fields
win. The default open and hover effects supply a background unless you
set one for that state.

Every field in `when` must match. Use exact strings, numbers or booleans,
or numeric bounds such as `{gte: 10, lt: 20}`. Missing and null values
never match. Conditions read the latest status without running commands.

| Widget | Example fields |
| --- | --- |
| Battery | `percent`, `charging`, `discharging`, `onBattery`, `watts`, `seconds`, `profile` |
| Brightness | `percent`, `keyboardPercent`, `keyboardLevel`, `keyboardMax` |
| Audio | `muted`, `output`, `input`, `outputs`, `inputs` |
| Bluetooth | `available`, `powered`, `blocked`, `discovering`, `connected`, `connectedCount`, `pairedCount`, `battery` |
| Media | `player`, `players`, `playing`, `title`, `artist`, `album`, `canSeek` |
| Network | `connected`, `wifiEnabled`, `wifiConnected`, `ethernetConnected`, `strength`, `linkSpeed` |
| Notifications | `available`, `dnd` |
| Resources | `metric`, `percent`, `groups`, `shortcut`, `cpu`, `ram`, `gpu` |
| Command widget | Top-level JSON fields from `status`, such as `enabled` and Night Light's `temperature` |

Brightness reports confirmed display and keyboard percentages. Keyboard
level and maximum use the hardware's own scale. Missing readings are null.

Bluetooth reports the lowest `battery` percentage among connected devices,
or null when none report a reading. Its active style applies while at least
one device is connected.

Media reports the selected player name in `player` and the number of
connected players in `players`. Its active style applies during playback.

Network reports Wi-Fi `strength` as a percentage from 0 to 100 and Ethernet
`linkSpeed` in Mbps. Each is null when its link is disconnected.

## Popups

Set `popup` in a shared style to customise existing panels. Shared settings
leave widgets without a panel alone. To give a widget a panel, put
`popup: {}` in its definition or individual override.

| Settings | Values |
| --- | --- |
| Surface | Same background, radius and border fields as the bar |
| Contents | `color`, `accent`, `muted`, `line`, `font` |
| Shadow | `shadow_color`, `shadow_blur` (0 to 48), `shadow_offset` (-16 to 16 vertically) |
| Dimensions | `width` (240 to 800, default 322), `height` (120 to 900, fits content by default) |
| Motion | `duration` (0 to 1000 ms, default 285 ms). Use 0 for an instant transition. |

Switching between nearby panels takes less time than moving across the
bar. With `reduced_motion: true`, panels fade in place over 200 ms when
you switch. Set the destination panel's `duration` to 0 to switch instantly.

The standard controls share the panel palette. A [custom panel](widgets.md#custom-panels)
can read `widget.tones.paper`, `ink`, `accent`, `muted`, `line` and `family`.
With a gradient, `paper` is the top colour. The popup accent defaults to
the widget's `active_color` and then the theme accent.

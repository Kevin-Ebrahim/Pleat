# Pleat

Pleat is a configurable status bar framework for Hyprland. We're designing it
for Omarchy first, with support for other Arch Linux setups running Hyprland.

**Status — Design stage.** This document describes the intended experience.
The implementation stack and configuration schema are still open.

## Compare the bar layouts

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

Imagine Wi-Fi, volume and battery sharing one rounded group. Click volume and
its pill separates from the group, unfolds into an audio mixer, then folds
back into place when dismissed. The other controls stay within reach.

Any group can behave this way. Widgets can share an island, sit in separate
pills or form a notch attached to the screen edge. Each island can respond
independently to events, such as a recording starting or a song changing.

Motion should feel fluid, with a little stretch when elements separate and
reconnect. Aim for smooth interaction and low idle power use on a laptop.

## Adding a widget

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

## Configuration

Pleat will use **YAML** for user configuration. Start with one file and use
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

### Fonts and icons

The native bar should follow Omarchy's palette and its `monospace` font
alias by default. This lets the same configuration follow each machine's
font selection. A widget can override its icon without changing the layout.

```yaml
theme:
  source: omarchy
  font: system
  icons: system

widgets:
  night-light:
    icon: "󰔎"
  spotify:
    icon: "app:spotify-client"
  vpn:
    icon: "./icons/vpn.svg"
```

These draft overrides apply equally to built-in and custom widgets.
A character uses the selected font. An `app:` name looks up the desktop
icon, including Omarchy's themed app icons. A relative SVG path travels
with the configuration. If a resource is missing, fall back to the widget's
default icon, then a built-in symbol. The browser study only previews
status glyphs and their outline fallbacks.

### Customisation

- Allow custom palettes, fonts and individual colour overrides. The bar
  must also work without Omarchy installed.
- Set shared defaults, refine them per group or widget, and apply rules based
  on state. For example, show a low battery in orange only when discharging.
- Expose content, appearance, geometry, typography, interactions, motion,
  popup behaviour, conditions and widget-specific options.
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

The [technology comparison](docs/technology.md) recommends trying standalone
Quickshell and Qt Quick first. It records what worked in a headless Wayland
test and what we still need to measure on Hyprland.

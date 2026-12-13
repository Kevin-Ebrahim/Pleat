# Pleat

Pleat is a configurable status bar framework for Hyprland. We're designing it
for Omarchy first, with support for other Arch Linux setups running Hyprland.

**Status — Design stage.** This document describes the intended experience.
The implementation stack and configuration format are still open.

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

Built-in and custom widgets use the same plugin system. A widget author
provides the behaviour, content and any widget-specific settings. Pleat
handles discovery, placement, shared styling and popup transitions.

**A practical test is Night Light.** A user should be able to drop in a
custom toggle, place it beside Bluetooth, choose its active colour and change
its click action without editing Pleat's source. When the graphical settings
editor arrives, it should discover that same widget and expose its settings
without the author having to register it again.

Simple actions should take little code. More complex widgets can supply a
custom panel and share controls with an optional Control Centre. Common tasks
belong in the panel, with advanced settings available through external apps.

## Configuration

Start with human-readable files. A single file is enough, and imports let
users organise larger setups however they like. The future graphical editor
will use the same setting definitions and configuration.

- Inherit Omarchy's colours by default. Allow custom palettes and individual
  colour overrides. The bar must also work without Omarchy installed.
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
validation, keep the last working configuration active. If a widget fails,
identify it and keep the rest of the bar usable.

## Next design question

Which implementation can support fluid split-and-merge animations, a simple
widget API and reliable recovery when a widget breaks? A useful first prototype
would exercise all three with the Night Light widget on a small island.

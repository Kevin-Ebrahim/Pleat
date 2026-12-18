# Pleat

<!-- impeccable:product-schema 1 -->

## Platform

Pleat is a Linux status bar for Hyprland. We design for Omarchy first.

## Users

People who customise their desktop by hand or with a coding agent need
to check status, adjust a device and return to work. Our starting point
is a laptop with limited horizontal space.

## Product principles

- Keep workspaces, time and essential controls visible. Open one panel
  at a time. Keep the other icons and click targets in place.
- Let widget authors add a control without editing Pleat's source.
  Give custom widgets the same placement, styles and bindings as built-ins.
- Follow the active Omarchy theme. Keep personal files separate so users
  can carry a layout between machines and preserve it through updates.
- Keep the bar usable after a bad edit or failed command. Tell the user
  which file or widget needs attention.

## Stack

Rust validates YAML and launches Quickshell. Qt Quick draws the bar.
Layouts can [import shared settings](docs/configuration.md#split-a-layout-across-files)
and change individual widgets by name.
The [architecture notes](docs/architecture.md) explain this choice.

## Future work

We want a graphical editor that previews the same settings people write
in YAML. Machine-specific overrides and switchable profiles could help
people share layouts. A shared control centre could reuse widget providers.
An update command should preview compatibility problems and support
rollback. These are plans. The [user guides](README.md#guides) cover
what works today.

# Pleat

<!-- impeccable:product-schema 1 -->

## Platform

Linux desktop

The visual studies run in a browser. Pleat itself is a native Linux status
bar for Hyprland, designed for Omarchy first.

## Users

People who customise their desktop by hand or with a coding agent. They
need to glance at status, adjust a device and get back to their work.
The first use case is a laptop with limited horizontal space.

## Product principles

- Keep very little visible at rest beyond workspaces, time and essentials.
  Let a single control unfold in place when more detail is needed.
- Give a custom widget the same settings and placement options as a built-in
  widget. Adding one must leave the framework's source untouched.
- Carry a configuration between machines and preserve personal changes
  through updates. Follow the active Omarchy theme by default.

## Stack

The native prototype uses Quickshell, Qt Quick and a Rust CLI and YAML validator.
See [technology](docs/technology.md) for the toolkit trade-offs and the
planned hybrid widget model.

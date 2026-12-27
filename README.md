<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/pleat-logo-dark.svg">
    <img src="docs/images/pleat-logo.svg" alt="Pleat" width="128">
  </picture>
</p>

<p align="center">
  <a href="https://github.com/Kevin-Ebrahim/Pleat/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Kevin-Ebrahim/Pleat?labelColor=393e49&amp;color=586e99"></a>
  <a href="https://github.com/Kevin-Ebrahim/Pleat/actions/workflows/verify.yml"><img alt="Build" src="https://img.shields.io/github/actions/workflow/status/Kevin-Ebrahim/Pleat/verify.yml?branch=main&amp;label=build&amp;labelColor=393e49"></a>
</p>

Pleat is a status bar for Hyprland. Switch workspaces, join Wi-Fi networks
and change audio devices from the bar. Group widgets into *islands* and
edit the layout in YAML. Pleat applies your changes when you save.

[![Pleat demo showing the Night Light schedule, volume controls, calendar and workspace switching](docs/images/pleat-demo.webp)](docs/images/pleat-demo.mp4 "Watch the 60 fps recording")

[Quick start](#quick-start) · [Using the bar](#using-the-bar) · [Customisation](#customise-the-bar) · [Troubleshooting](#troubleshooting) · [Guides](#guides) · [Development](#development)

> The guides on `main` follow development. If you downloaded v0.3.0,
> use the [v0.3.0 guides](https://github.com/Kevin-Ebrahim/Pleat/tree/v0.3.0#readme)
> or the README in your archive. [Build from source](docs/installation.md#build-from-source)
> for Quick Access, Codex usage, the widget skill and the dynamic island's
> new options (`recording`, `microphone`, `camera` and `neighbors: push`).

## Quick start

Pleat runs on one screen in a Hyprland session. Install Quickshell 0.3.2
and Qt 6.9 or newer. Make sure `qs` is on your `PATH`.

### Run the portable version

Download `pleat-linux-x86_64.tar.gz` and its `.sha256` file from the
[latest release](https://github.com/Kevin-Ebrahim/Pleat/releases/latest).
[Verify the checksum](docs/installation.md#use-a-linux-x86_64-archive),
then run these commands in the download folder.

```sh
tar -xzf pleat-linux-x86_64.tar.gz
cd pleat
./pleat start
```

The default layout shows workspaces on the left, the clock in the centre
and system controls on the right. Click the clock to open the calendar.
Run `./pleat stop` to quit.

### Install for your account

You can keep running Pleat from the extracted folder. To run it from
any directory, stop the portable copy and install it once.

```sh
./pleat stop
./pleat install
pleat start
```

The installer adds `pleat` to `~/.local/bin`. It leaves your existing bar
and login settings alone. To start Pleat at login, add `pleat start` to
your Hyprland autostart commands.

Each copy controls its own bar. The guides use `pleat` for the installed
copy. For a portable copy or checkout, run `./pleat` from its folder
and [use the local examples](docs/installation.md#which-copy-am-i-running).

## Using the bar

Click a widget to open its panel. Click it again or press Escape while
the panel has focus to close it.

| Task | Default controls |
| --- | --- |
| Switch windows | Hover over an occupied workspace and click a window title. |
| Change workspaces | Click a workspace number or scroll over the strip. |
| Change the time format | Right-click the clock to switch between 12-hour and 24-hour time. |
| Check [CPU, RAM and GPU usage](docs/usage.md#resource-monitors) | Click the dials for details or right-click to open btop. |
| Adjust audio | Scroll over the speaker for volume, right-click to mute or click to choose a device. |
| Join Wi-Fi | Open Network, select a network under **Nearby** and choose **Connect**. |
| Pair a device | Open Bluetooth, choose **Pair new device**, select the device and choose **Pair**. |

The [usage guide](docs/usage.md) covers [power profiles](docs/usage.md#battery-and-power-profiles),
[Night Light schedules](docs/usage.md#night-light), [world clocks](docs/usage.md#world-clock)
and [weather forecasts](docs/usage.md#weather).

## Customise the bar

Run `pleat edit` to open your layout. On the first edit, Pleat copies
the [default layout](config/pleat.yaml) to
[`~/.config/pleat/pleat.yaml`](docs/configuration.md#choose-the-file).

To put a timer beside the clock, replace just the `islands` section
with the following YAML. Keep the top-level `widgets` section below it.

```yaml
islands:
  - id: time
    position: center
    widgets: [bar.clock, timer]
  - id: resources
    padding: 0
    position: right
    widgets: [resources]
  - id: system
    position: right
    widgets: [media, notifications, brightness, bluetooth, network, night-light, audio, battery]
```

Save the file. Click the timer beside the clock, choose a preset and
press **Start**. The countdown stays visible when you close the panel.

Run `pleat widgets` to list placed and available widgets.
You can also [preview a layout](docs/configuration.md#preview-a-layout)
with [split controls](config/examples/split.yaml), a [notch](config/examples/notch.yaml)
or [individual pills](config/examples/pills.yaml) without changing your file.
In the dynamic island example, play some music and click the waveform
beside the clock to open playback controls.

Pleat follows your Omarchy theme when available. You can also
[set your own colours and fonts](docs/styling.md#colours).

### Build a widget with Codex

If `pleat --help` doesn't list `skill`,
[build and install the development version](docs/installation.md#build-from-source)
first. Run `pleat skill install`, start a new Codex session in your
widget folder and try this prompt.

> $pleat-widget Make me a GitHub widget that shows my open pull requests and lets me open them from a popup.

To compare designs before choosing one, ask for alternatives.

> $pleat-widget Prototype three layouts for a bus departures popup. Let me switch between them in the preview.

The [skill](config/skills/pleat-widget/SKILL.md) uses Pleat's templates,
checks and live preview. Review scripts and QML before running them.
You can [remove the skill](docs/installation.md#widget-authoring-skill)
without affecting your widgets.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| `pleat` is missing after installation | Run `~/.local/bin/pleat --version`. If it works, add `~/.local/bin` to your `PATH`. |
| The bar won't start | Run `pleat check` to validate the layout, then `pleat` in the foreground to see logs. Press Ctrl+C to quit. |
| A saved change doesn't appear | Run `pleat status` to see the active file and last error. Pleat keeps the last valid layout. Fix the error and save again. |
| A widget is missing | Run `pleat widgets` to check placement, then check the [widget dependencies](docs/installation.md#widget-dependencies). Media only appears when a compatible player is available. |

## Guides

- [Update or remove Pleat](docs/installation.md#updates-and-removal) without losing your layout.
- [Use the bar](docs/usage.md) to manage devices, networks and time zones.
- [Configure the layout](docs/configuration.md) to move widgets, change workspace markers or bind clicks.
- [Style the bar and panels](docs/styling.md) with colours, fonts and rules for live readings.
- [Create and preview a widget](docs/widgets.md#try-a-starter) alongside your running bar.
- [Install and update widgets](docs/widgets.md#install-and-update-widgets) from a local folder or Git repository.
- [Share a widget folder](docs/widgets.md#share-a-widget-folder) and use the same definition more than once.

## Development

[Install the build tools](docs/installation.md#build-from-source), then run
these commands from the repository root. Stop any installed bar first
with `pleat stop`.

```sh
cargo build --release --locked --target-dir target
./pleat --config config/examples/split.yaml
```

This runs the checkout in the foreground with a sample layout. Press
Ctrl+C to quit. Without `--config`, the checkout and installed release
share your personal layout. Rebuild after Rust changes. YAML and QML
changes load while Pleat runs.

See [how Pleat works](docs/architecture.md), [how to verify a change](docs/architecture.md#verify-a-change)
and the [design goals](PRODUCT.md). The [glossary](docs/glossary.md)
explains the terms used in the guides.

## Licence

Pleat is available under the [MIT licence](LICENSE).

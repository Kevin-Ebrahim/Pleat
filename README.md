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

Pleat is a customisable status bar for Hyprland, designed for Omarchy.

Group widgets into *islands* and choose where they sit on the bar.
The dynamic island can show a music waveform on one side of the clock
and a countdown on the other. Edit the layout in YAML and see your
changes when you save.

<p>
  <a href="docs/images/pleat-demo.mp4" title="Watch the demo at 60 fps"><picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/pleat-demo-still.webp">
    <img src="docs/images/pleat-demo.webp" width="100%" alt="Switching tracks in Pleat, rotating the world clock globe and playing the screen recording in Quick Access">
  </picture></a>
</p>

[Quick start](#quick-start) · [Layouts](#layouts) · [Using Pleat](#using-pleat) · [Customisation](#customisation) · [Widgets](#building-widgets) · [Documentation](#documentation) · [Development](#development)

> This README follows `main`. If you downloaded Pleat, see the
> [v0.3.0 guides](https://github.com/Kevin-Ebrahim/Pleat/tree/v0.3.0#readme)
> or the README in your archive. Quick Access, Codex usage, the widget
> skill and the new dynamic island options (`recording`, `microphone`,
> `camera`, `neighbors: push`) require a [source build](docs/installation.md#build-from-source).

## Features

- Use the [dynamic island](docs/configuration.md#show-activities-around-the-clock)
  to see which apps use your camera or microphone through PipeWire.
  Mute a microphone or stop an Omarchy screen recording from the bar.
- Switch audio devices, join Wi-Fi and pair Bluetooth devices.
  Set separate [brightness levels](docs/configuration.md#adjust-brightness)
  for AC and battery power.
- Use [Quick Access](docs/usage.md#quick-access) to copy screenshots, play recordings
  or keep your computer awake. On Omarchy, pick a theme and wallpaper.
- Find the apps using the most [CPU, RAM or GPU](docs/usage.md#resource-monitors).
  Check your [battery history](docs/usage.md#battery-and-power-profiles)
  or [Codex quota and token usage](docs/usage.md#codex-usage).
- Compare daylight across cities on the [world clock globe](docs/usage.md#world-clock)
  or get [rain notices](docs/configuration.md#weather) under the clock.
- [Share a layout across machines](docs/configuration.md#share-a-layout-across-machines)
  with a profile for each host. [Build custom widgets](#building-widgets)
  and preview them alongside your bar.

## Layouts

Select a layout to open its YAML. You can also
[preview it on your desktop](docs/configuration.md#preview-a-layout)
without changing your own layout.

<p>
  <a href="config/pleat.yaml"><picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/layouts/default-light.webp">
    <img src="docs/images/layouts/default.webp" width="100%" alt="Default — workspaces on the left, clock in the centre, resource monitors and system controls on the right">
  </picture></a><br>
  <a href="config/examples/dynamic-island.yaml"><picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/layouts/dynamic-island-light.webp">
    <img src="docs/images/layouts/dynamic-island.webp" width="100%" alt="Dynamic island — a music waveform and countdown on either side of the clock">
  </picture></a><br>
  <a href="config/examples/notch.yaml"><picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/layouts/notch-light.webp">
    <img src="docs/images/layouts/notch.webp" width="100%" alt="Notch — one island centred against the top edge of the screen">
  </picture></a><br>
  <a href="config/examples/pills.yaml"><picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/layouts/pills-light.webp">
    <img src="docs/images/layouts/pills.webp" width="100%" alt="Pills — a separate rounded border around each system widget">
  </picture></a><br>
  <a href="config/examples/split.yaml"><picture>
    <source media="(prefers-color-scheme: light)" srcset="docs/images/layouts/split-light.webp">
    <img src="docs/images/layouts/split.webp" width="100%" alt="Split — two groups on the right, one for controls and one for connection and battery status">
  </picture></a>
</p>

<sub>Sample readings on <a href="docs/images/RETRO-82-LICENSE">The Journey</a> from Omarchy's Retro 82 theme.</sub>

## Quick start

Pleat runs on one screen in a Hyprland session. Install Quickshell 0.3.2
and Qt 6.9 or newer. Make sure `qs` is on your `PATH`.

### Try the portable version

Download `pleat-linux-x86_64.tar.gz` and its `.sha256` file from the
[latest release](https://github.com/Kevin-Ebrahim/Pleat/releases/latest).
[Verify the checksum](docs/installation.md#use-a-linux-x86_64-archive),
then run these commands in the download folder.

```sh
tar -xzf pleat-linux-x86_64.tar.gz
cd pleat
./pleat start
```

Click the clock to open the calendar. Run `./pleat stop` to quit.
Pleat leaves your existing bar and login settings alone.

### Install for your account

To run Pleat from any directory, stop the portable copy and install it
from the extracted folder.

```sh
./pleat stop
./pleat install
pleat start
```

The installer links `pleat` into `~/.local/bin`. To start Pleat at login,
add `pleat start` to your Hyprland autostart commands.

Each copy controls its own bar. Use `pleat` for the installed copy
and `./pleat` from [the portable folder or checkout](docs/installation.md#which-copy-am-i-running).

## Using Pleat

Click a widget to open its panel. Click it again or press Escape while
the panel has focus to close it.

| Task | Default controls |
| --- | --- |
| Switch workspaces | Click a workspace number or scroll over the strip. |
| Find a window | Hover over an occupied workspace, then click a window title. |
| Change the time format | Right-click the clock to switch between 12-hour and 24-hour time. |
| Inspect resource usage | Click the dials for details or right-click to open btop. |
| Adjust audio | Scroll over the speaker for volume, right-click to mute or click to choose a device. |
| Join Wi-Fi | Open Network, select a network under **Nearby** and choose **Connect**. |
| Pair a device | Open Bluetooth, choose **Pair new device**, select the device and choose **Pair**. |

Media appears when a compatible player connects. Notifications need
Omarchy Shell. [Night Light](docs/usage.md#night-light) uses Omarchy
and Hyprsunset. The tray, weather and Quick Access are optional widgets
you can add to your layout.

## Customisation

Run `pleat edit`. On the first edit, Pleat copies the
[default layout](config/pleat.yaml) to
[`~/.config/pleat/pleat.yaml`](docs/configuration.md#choose-the-file).

To put a timer beside the clock, insert these three lines directly below
`islands:` in the default layout. Keep the other islands in place.

```yaml
  - id: time
    position: center
    widgets: [bar.clock, timer]
```

Save the file. Click the timer, choose a preset and press **Start**.
Close the panel and the countdown stays beside the clock. If an edit
fails, Pleat keeps the last working layout until you fix it and save.

Run `pleat widgets` to see what's available. To add the
[system tray](docs/usage.md#system-tray), put `tray` before `media` in
the `system` island's widget list. The tray appears when an app registers
an icon.

Pleat follows your Omarchy theme when available. You can also
[choose your own colours and fonts](docs/styling.md#colours) or
[change the workspace markers](docs/configuration.md#workspaces).

## Building widgets

A YAML widget can run a command or show progress beside the clock.
For a custom panel, try the QML popup template in your projects folder.

```sh
pleat widget new reading-note --template popup
pleat widget check reading-note
pleat widget preview reading-note
```

Click the note icon. Replace `Time to read` in `reading-note/widget.yaml`
and save. The open panel updates. Try the copy button, then press Ctrl+C
in the terminal to close the preview. Your regular bar keeps running.

Review scripts and QML before previewing or [installing a widget](docs/widgets.md#install-and-update-widgets).
They run with your permissions.

### With Codex

If `pleat --help` doesn't list `skill`, [build and install the development
version](docs/installation.md#build-from-source) first.
Run `pleat skill install`, start a new Codex session in your widget
folder and try this prompt.

> $pleat-widget Build a GitHub widget that shows the number of pull requests waiting for my review. Let me open each one from the panel.

You can also [compare designs in a preview](docs/widgets.md#compare-designs-with-codex)
or [use the skill from a checkout](docs/installation.md#widget-authoring-skill).

## Documentation

- [Install, update or remove Pleat](docs/installation.md)
- [Use the bar with a mouse or keyboard](docs/usage.md)
- [Arrange islands, bind shortcuts and set up profiles](docs/configuration.md)
- [Style widgets and panels](docs/styling.md)
- [Create, install and share widgets](docs/widgets.md)

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| `pleat` is missing after installation | Run `~/.local/bin/pleat --version`. If it works, add `~/.local/bin` to your `PATH`. |
| The bar won't start | Run `pleat check` to validate the layout, then `pleat` in the foreground to see logs. Press Ctrl+C to quit. |
| A saved change doesn't appear | Run `pleat status` to see the active file and last error. Fix the error and save again. |
| A widget is missing | Run `pleat widgets` to check placement, then check the [widget dependencies](docs/installation.md#widget-dependencies). |

## Development

[Install the build tools](docs/installation.md#build-from-source) and
stop any installed bar with `pleat stop`. Run these commands from the
repository root to try the split layout.

```sh
cargo build --release --locked --target-dir target
./pleat --config config/examples/split.yaml
```

This runs the checkout in the foreground. Press Ctrl+C to quit.
Without `--config`, the checkout and installed copy share your personal
layout. Rebuild after Rust changes. YAML and QML changes load while
Pleat runs.

See [how Pleat works](docs/architecture.md), [how to verify a change](docs/architecture.md#verify-a-change)
and the [design goals](PRODUCT.md). The [glossary](docs/glossary.md)
explains the terms used in the guides.

## Licence

Pleat is available under the [MIT licence](LICENSE).

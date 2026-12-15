<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/pleat-logo-dark.svg">
    <img src="docs/images/pleat-logo.svg" alt="Pleat" width="128">
  </picture>
</p>

Pleat is a status bar for Hyprland. Group widgets into islands, open a
panel from the bar and edit the layout in YAML while Pleat runs. The
current prototype supports one screen.

[![Pleat demo showing the Night Light schedule, volume controls, calendar and workspace switching](docs/images/pleat-demo.webp)](docs/images/pleat-demo.mp4 "Watch the 60 fps recording")

## Features

- Arrange widgets in [separate groups](config/examples/split.yaml),
  [a notch](config/examples/notch.yaml) or [individual pills](config/examples/pills.yaml).
- Control audio, Bluetooth, Wi-Fi, power profiles and Night Light from the bar.
- Adjust brightness, control media playback and review notifications.
- Follow your Omarchy theme or choose your own colours and fonts.
- Add widgets with shell commands and build custom panels in QML.

## Quick start

Pleat runs on Hyprland with Quickshell 0.3.2 and Qt 6.9 or newer.

Download `pleat-linux-x86_64.tar.gz` from [GitHub Releases](https://github.com/Kevin-Ebrahim/Pleat/releases)
and extract it. Run the following command from the extracted `pleat` folder.

```sh
./pleat start
```

Click the speaker to open Audio or scroll over it to adjust the volume.
Run `./pleat stop` to quit. You can keep using Pleat from this folder.

See the [installation guide](docs/installation.md) to verify the download,
check widget dependencies or [build from source](docs/installation.md#build-from-source)
if a release is unavailable.

## Installation

To run Pleat from any directory, stop the portable bar and install it
for your user account.

```sh
./pleat stop
./pleat install
pleat start
```

The installer puts `pleat` in `~/.local/bin`. It leaves your existing bar
and autostart settings alone. See [updates and removal](docs/installation.md#updates-and-removal).

## Customise the bar

Run `pleat edit` or `./pleat edit` for the portable copy. The first edit
creates `~/.config/pleat/pleat.yaml` and opens it in your editor.

Replace the `islands` section with these two groups to separate
connectivity from audio and power.

```yaml
islands:
  - id: connectivity
    widgets: [bluetooth, network]
  - id: controls
    widgets: [audio, battery]
```

On Omarchy, add `night-light` to either group to keep it on the bar.
Save the file. The icons regroup while the clock and workspaces stay in
place. If an edit fails, the previous layout stays on screen. Run
`pleat status` to see the error.

## Guides

- [Use the bar](docs/usage.md) to connect devices, switch networks and adjust power settings.
- [Configure the layout](docs/configuration.md) to move widgets or try another example.
- [Style the bar and panels](docs/styling.md) with colours, typography and rules.
- [Write a widget](docs/widgets.md) with a command or a custom QML panel.

For contributors, see [how Pleat works](docs/architecture.md),
[how to verify a change](docs/architecture.md#verify-a-change) and the
[design goals](PRODUCT.md). The [glossary](docs/glossary.md) explains
the terms used in the guides.

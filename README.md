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

## Installation

Use Hyprland with Quickshell 0.3.2 and Qt 6.9 or newer. See the
[installation guide](docs/installation.md) for widget dependencies and
[archive instructions](docs/installation.md#use-a-linux-x86_64-archive).

To build from a checkout with Rust installed through rustup, run this in
the repository root.

```sh
cargo build --release --locked --target-dir target
```

## Quick start

Run these commands from the checkout or extracted directory. The copy
leaves an existing personal layout untouched.

```sh
dir="${XDG_CONFIG_HOME:-$HOME/.config}/pleat"
mkdir -p "$dir"
cp -n config/pleat.yaml "$dir/pleat.yaml"
```

Outside Omarchy, [remove Night Light](docs/installation.md#outside-omarchy)
from your layout before starting.

```sh
./pleat check
./pleat start
```

Click the speaker to open Audio. Scroll over the speaker to change the
volume. Keep Pleat running for the next step. To quit, run `./pleat stop`.

## Customise the bar

Open `~/.config/pleat/pleat.yaml` (or `$dir/pleat.yaml` if you set
`XDG_CONFIG_HOME`). In the default layout, replace the `islands` section
with these two groups to separate connectivity from audio and power.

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
`./pleat status` to see the error.

## Guides

- [Use the bar](docs/usage.md) to connect devices, switch networks and adjust power settings.
- [Configure the layout](docs/configuration.md) to move widgets or try another example.
- [Style the bar and panels](docs/styling.md) with colours, typography and rules.
- [Write a widget](docs/widgets.md) with a command or a custom QML panel.

For contributors, see [how Pleat works](docs/architecture.md),
[how to verify a change](docs/architecture.md#verify-a-change) and the
[design goals](PRODUCT.md). The [glossary](docs/glossary.md) explains
the terms used in the guides.

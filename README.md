# Pleat

Pleat is a status bar for Hyprland. Group controls into islands, click an
icon to open its panel and edit the layout in YAML while the bar runs.
This prototype supports one screen. It includes layouts for
[split controls](examples/split.yaml), a [notch](examples/notch.yaml),
[individual pills](examples/pills.yaml) and a
[dynamic island for playback](examples/dynamic-island.yaml).

## Get started

Use Hyprland with Quickshell 0.3.2 and Qt 6.9 or newer. Audio uses PipeWire
and WirePlumber. NetworkManager handles Wi-Fi and Ethernet. Pleat uses
`nmcli` to toggle Wi-Fi and show local IPv4 addresses. Bluetooth uses BlueZ
and `gdbus` (Arch's `glib2` package). UPower supplies battery readings.
Install `brightnessctl` for [display and keyboard backlights](docs/configuration.md#adjust-brightness).
[Media controls](docs/configuration.md#control-playback) use Quickshell's built-in MPRIS support.
The [notification panel](docs/configuration.md#review-notifications) uses Omarchy's running notification service.
Outside Omarchy, [replace or remove Night Light](docs/configuration.md#use-the-controls)
before starting.

From a Git checkout, install Rust through rustup and build the CLI.

```sh
cargo build --release --locked --target-dir target
```

The checkout launcher runs `target/release/pleat`. Rebuild it after changing
Rust code. YAML and QML edits need no build.

If you have a Linux x86_64 archive, keep the executable, `native/` and
`config/` together. Check the download and extract it in an empty directory.

```sh
sha256sum --check pleat-linux-x86_64.tar.gz.sha256
tar -xzf pleat-linux-x86_64.tar.gz
cd pleat
```

## Run the bar

```sh
./pleat check
./pleat widgets
./pleat start
./pleat status
```

Run `./pleat` in the foreground to see logs. Use `./pleat stop` to stop
the instance started from this directory. Pleat leaves autostart alone.

To try a different layout, stop the current instance and run
`./pleat --config examples/pills.yaml`. Save an edit to apply it.
If the layout stops updating, `./pleat status` shows the active file,
revision and last error. Fix the file and save again. The previous bar
stays usable during a failed edit.

## Guides

- [Choose a layout and use the controls](docs/configuration.md)
- [Style the bar and its panels](docs/styling.md)
- [Add a widget or write a QML panel](docs/widgets.md)
- [Follow an edit through the code](docs/architecture.md) or [run the release checks](AGENTS.md)
- [Read the design goals](PRODUCT.md) or [try the offline browser studies](docs/visuals/README.md)

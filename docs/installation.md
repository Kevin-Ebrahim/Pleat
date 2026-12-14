# Install Pleat

Pleat runs on one screen in a Hyprland session. Install Quickshell 0.3.2
and Qt 6.9 or newer. The `qs` executable must be on your path.

## Widget dependencies

Choose the services you need for the widgets in your layout.

| Widget | Requirements |
| --- | --- |
| Audio | PipeWire and WirePlumber |
| Bluetooth | BlueZ and `gdbus` (part of `glib2` on Arch). For headset profiles, add `pactl` and use PulseAudio or PipeWire with `pipewire-pulse`. |
| Brightness | `brightnessctl` |
| Timer | `notify-send` from `libnotify` and a desktop notification service for alerts |
| Clock (manual time zones) and World Clock | `tzdata` and GNU `date` from `coreutils` |
| Media | An MPRIS-compatible player |
| Notifications | Omarchy Shell with its notification service running |
| Network | NetworkManager and `nmcli`. Install `iw` for Wi-Fi frequency and link speed. The settings button opens `nm-connection-editor` or runs `nmtui` via `xdg-terminal-exec`. |
| Battery | UPower for readings, `powerprofilesctl` for optional profile switching |
| Night Light | Omarchy's Night Light commands and Hyprsunset |

## Build from source

Install Git and rustup. If you already have a checkout, run just the last
command from its root.

```sh
git clone https://github.com/Kevin-Ebrahim/Pleat.git
cd Pleat
cargo build --release --locked --target-dir target
```

The checkout launcher runs `target/release/pleat`. Rebuild after changing
Rust code. YAML and QML edits need no build.

## Use a Linux x86_64 archive

If you have the archive and its checksum file, put both in an empty
directory. Check the archive before extracting it.

```sh
sha256sum --check pleat-linux-x86_64.tar.gz.sha256
tar -xzf pleat-linux-x86_64.tar.gz
cd pleat
```

Keep the executable, `ui/` and `config/` together.

## First launch

Follow the [quick start](../README.md#quick-start) to create your layout
and start the bar. Pleat leaves your desktop's autostart settings alone.

### Outside Omarchy

The bundled Night Light widget calls Omarchy commands. After copying
your [personal layout](../README.md#quick-start), remove `night-light`
from the island's widget list. The default island then looks like this.

```yaml
islands:
  - id: system
    position: right
    widgets: [bluetooth, network, audio, battery]
```

You can also [supply your own commands](widgets.md#adjust-a-number).
Pleat uses its built-in colours when it cannot find an Omarchy theme.

# Install Pleat

Pleat runs on one screen in a Hyprland session. Install Quickshell 0.3.2
and Qt 6.9 or newer. The `qs` executable must be on your path.

## Use a Linux x86_64 archive

Download `pleat-linux-x86_64.tar.gz` and `pleat-linux-x86_64.tar.gz.sha256`
from the same [GitHub release](https://github.com/Kevin-Ebrahim/Pleat/releases).
In the directory containing both files, check the archive before extracting it.

```sh
sha256sum --check pleat-linux-x86_64.tar.gz.sha256
```

If the check prints `OK`, extract the archive and start Pleat.

```sh
tar -xzf pleat-linux-x86_64.tar.gz
cd pleat
./pleat start
```

The portable copy uses the bundled layout until you create a personal one.
Run `./pleat edit` to customise it or `./pleat stop` to quit. Keep `pleat`,
`ui/` and `config/` together if you move the folder.

## Install for your account

Stop the portable bar with `./pleat stop` if it's running. Then run
`./pleat install` inside the extracted folder. You can delete the extracted
folder once installation succeeds.

Pleat copies the executable, UI and default settings to `~/.local/lib/pleat/`.
It links `~/.local/bin/pleat` to `~/.local/lib/pleat/pleat`. If your shell can't find
`pleat`, add `~/.local/bin` to your `PATH` or run `~/.local/bin/pleat start`.

Use `pleat` in place of `./pleat` throughout the guides. Run `pleat start`
to launch the installed bar. Only the copy you launched can control that bar.

### Widget authoring skill

Run `pleat skill install` to link the installed copy of
[`pleat-widget`](../config/skills/pleat-widget/SKILL.md) into
`~/.agents/skills/pleat-widget`. Pleat leaves any existing file or
unrelated link there alone. Start a new Codex session to use the skill.

The link follows Pleat updates. Both `pleat skill remove` and
`pleat uninstall` remove the link and leave your widget sources in place.

For a portable copy or checkout, point your agent at
`config/skills/pleat-widget/SKILL.md` and tell it which `./pleat` to run.

## Updates and removal

Stop the installed bar before updating it.

```sh
pleat stop
pleat update
pleat start
```

`pleat update` checks GitHub for a newer stable release and verifies the
archive against its SHA-256 digest. It uses `tar` to unpack the update and
checks your layout with the new executable before replacing the old copy.
You can also download a newer release and run `./pleat install` again.

To remove the installed copy, run `pleat stop` and then `pleat uninstall`.
Your [personal layout and widgets](configuration.md#choose-the-file) stay
in place. To remove a portable copy, stop it and delete its extracted folder.

## Widget dependencies

Choose the services you need for the widgets in your layout.
Install Git if you want to [install or update widgets](widgets.md#install-and-update-widgets)
from HTTPS repositories. Local packages work without Git.

| Widget | Requirements |
| --- | --- |
| Audio, Camera and Microphone | PipeWire and WirePlumber |
| Bluetooth | BlueZ and `gdbus` (part of `glib2` on Arch). For headset profiles, add `pactl` and use PulseAudio or PipeWire with `pipewire-pulse`. |
| Brightness | `brightnessctl` |
| Timer | `notify-send` from `libnotify` and a desktop notification service for alerts |
| Clock (manual time zones) and World Clock | `tzdata` and GNU `date` from `coreutils` |
| Media | An MPRIS-compatible player |
| Notifications | Omarchy Shell with its notification service running |
| Network | NetworkManager and `nmcli`. Install `iw` for Wi-Fi frequency and link speed. The settings button opens `nm-connection-editor` or runs `nmtui` via `xdg-terminal-exec`. |
| Battery | UPower for readings, `notify-send` and a desktop notification service for alerts, `powerprofilesctl` for profile switching |
| Night Light | Omarchy's Night Light commands and Hyprsunset |

### Outside Omarchy

Pleat uses its built-in colours and fonts when it can't find an Omarchy
theme. It hides the bundled Night Light control when the `omarchy` command
is missing. You can [supply your own commands](widgets.md#adjust-a-number).
Notifications appear only when Pleat can connect to Omarchy Shell.

## Build from source

Install Git, rustup, a C compiler and CMake. If you already have a checkout,
run just the last command from its root.

```sh
git clone https://github.com/Kevin-Ebrahim/Pleat.git
cd Pleat
cargo build --release --locked --target-dir target
```

The checkout launcher runs `target/release/pleat`. Rebuild after changing
Rust code. YAML and QML edits need no build.

Run `./pleat start` from the repository root. You can now
[use the bar](../README.md#using-the-bar) or [install it for your account](#install-for-your-account).

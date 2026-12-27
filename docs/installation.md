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

The archive includes the README, guides in `docs/` and examples in
`config/examples/` for that release.

Run `./pleat edit` to customise the layout or `./pleat stop` to quit.
Keep `pleat`, `ui/` and `config/` together if you move the folder.

## Install for your account

Stop the portable bar with `./pleat stop` if it's running. If you're
replacing a running installation, stop it with `pleat stop` too.
Run `./pleat install` inside the extracted folder or checkout. The
installer copies the examples along with the bar. Keep the extracted
folder if you want to read the guides offline.

Pleat copies the executable, UI and default settings to `~/.local/lib/pleat/`.
It links `~/.local/bin/pleat` to `~/.local/lib/pleat/pleat`. If your shell can't find
`pleat`, add `~/.local/bin` to your `PATH` or run `~/.local/bin/pleat start`.

Run `pleat start` to launch the installed bar.

## Which copy am I running?

Run `pleat status` to check the installed bar. To check a portable copy
or checkout, run `./pleat status` from its directory. Each copy controls
its own bar, but all copies share your personal layout by default.

The guides use the installed commands and paths. For a portable copy or
checkout, make both substitutions from the directory containing `pleat`.

| | Installed | Portable or checkout |
| --- | --- | --- |
| Command | `pleat` | `./pleat` |
| Examples | `~/.local/lib/pleat/config/examples/` | `config/examples/` |

Use the examples from the copy you're running. A checkout can report
the same version as a release even when it includes newer commands or widgets.
Run `pleat --help` to see the commands and `pleat widgets` to list widgets.

## Widget authoring skill

If `pleat --help` lists `skill`, run `pleat skill install` to link
[`pleat-widget`](../config/skills/pleat-widget/SKILL.md) into
`~/.agents/skills/pleat-widget`. Pleat leaves any existing file or
unrelated link there alone. Start a new Codex session to use the skill.

The link follows Pleat updates. Both `pleat skill remove` and
`pleat uninstall` remove the link and leave your widget sources in place.

For a portable copy or checkout that includes the skill, point your agent at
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
To try changes on `main`, [build from source](#build-from-source).
Stop the installed bar before running `./pleat install` again from a
checkout or a downloaded archive.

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
| [Codex usage](usage.md#codex-usage) | Local Codex session logs in `$CODEX_HOME` (usually `~/.codex`) |
| Timer | `notify-send` from `libnotify` and a desktop notification service for alerts |
| Clock (manual time zones) and World Clock | `tzdata` and GNU `date` from `coreutils` |
| Media | An MPRIS-compatible player. The [queue controls](configuration.md#control-playback) need Sonora. |
| Notifications | Omarchy Shell with its notification service running |
| Network | NetworkManager and `nmcli`. Install `iw` for Wi-Fi frequency and link speed. The settings button opens `nm-connection-editor` or runs `nmtui` via `xdg-terminal-exec`. |
| Battery | UPower for readings, `notify-send` and a desktop notification service for alerts, `powerprofilesctl` for profile switching |
| Night Light | Omarchy's Night Light commands and Hyprsunset |
| [Quick Access](usage.md#quick-access) | `wl-clipboard` to copy captures, FFmpeg for video thumbnails and Qt Multimedia with a video backend for playback. Theme and wallpaper controls use Omarchy. |
| [Resource monitors](configuration.md#resource-monitors) | `nvidia-smi` for NVIDIA readings. To open btop, install `btop` and either `omarchy-launch-tui` on Omarchy or `xdg-terminal-exec` elsewhere. |
| [Screen recording](configuration.md#screen-recording) | Omarchy's screen recorder. Pleat follows recordings started by Omarchy and uses `omarchy-capture-screenrecording` to stop them. |
| [Weather](configuration.md#weather) | Internet access for Open-Meteo city searches and forecasts |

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

Stop any installed bar with `pleat stop`. From the repository root,
run `./pleat start` to [try the checkout](../README.md#using-the-bar)
or `./pleat install` to [install it for your account](#install-for-your-account).

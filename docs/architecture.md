# How Pleat works

The Rust CLI reads the layout and starts one Quickshell process. Qt Quick
draws the bar and its panels. See the [glossary](../GLOSSARY.md) for the
terms used in both parts.

## From YAML to the screen

1. `src/launcher.rs` looks beside the executable for `config/` and `ui/`.
   For a checkout build in `target/<profile>/` it looks beside `Cargo.toml`.
   Keep `ui/shell.qml` and `ui/qmldir` together.
2. `src/config/` reads YAML, resolves the theme and styles and checks island
   placement. The catalogue in `src/widgets/` resolves definitions and local
   overrides. It checks control fields after merging. `src/assets.rs` tracks
   local images and panel files through symlinks.
3. The CLI serialises a snapshot with a path, sorted watch list and either
   a configuration or an error. The launch environment holds the first
   valid snapshot and the executable path. Later checks use the same
   executable with `check --json --config`.
4. `ui/LiveConfig.qml` waits for 120 ms without a save before starting
   a check. A later save supersedes an in-flight result. On failure the
   bar keeps the last valid layout and watches both sets of paths. Creating
   a missing definition can repair the layout without another edit.
   Reordering ordinary keys leaves the revision unchanged. List order
   and the order of selection options affect the result.
5. `ui/widgets/WidgetModel.qml` moves existing widgets and applies appearance
   changes in place. Changes to a source, command, control field or polling
   interval replace that provider. The panel and icon share one provider.
   `ui/popup/PopupHost.qml` owns focus, animation and dismissal.

Rust validates the settings before launch. QML checks readings as they
arrive. A command can fail independently. A custom panel runs inside
Quickshell and can block the bar. See the [widget guide](widgets.md)
for the command and panel interfaces.

## UI components

Each built-in widget keeps its provider and panel together under
`ui/widgets/`. Shared controls live in `ui/components/`, bar layout in
`ui/bar/` and popup handling in `ui/popup/`.

Register QML types in `ui/qmldir`. When a nested file uses another Pleat
type, import the UI root (`import ".."` or `import "../.."`), even for
types in the same folder. Quickshell can miss these at runtime even when
`qmllint` passes.

## Verify a change

Follow the [contributor checks](../AGENTS.md). `scripts/verify` uses Git,
GNU tar and the pinned Rust toolchain. It needs Qt 6 `qmllint`, Quickshell,
Python 3.11 or newer, Sway, `swaymsg`, `grim` and the Adwaita fonts.
Run it as a regular user. It packs tracked files from the working tree,
so stage new resources before running the check.

The script extracts the archive in a temporary directory and runs the
headless desktop tests against that copy. A successful run leaves the
archive and SHA-256 checksum in `target/dist/`. The GitHub workflow runs
on pull requests, pushes to main and version tags starting with `v`.
The workflow only verifies the build. If a check fails, download the
verification log from the workflow run.

## Why Quickshell

Pleat runs independently of Omarchy's plugin registry. Quickshell exposes
[Hyprland workspaces][hyprland], [PipeWire audio][pipewire],
[edge panels][panel] and [input masks][mask]. This costs a separate
process and requires compatibility checks across Qt and Quickshell builds.

A C++ host with [LayerShellQt][layerqt] would give us control of the QML
engine and leave window setup and desktop services to us. [GTK 4][gtk]
with [Layer Shell][gtklayer] would suit an editor but need custom
[animation][gtkframes]. [Iced][iced] with [iced_layershell][icedlayer]
would put drawing in Rust and require a new way to load custom panels.

## Earlier desktop experiments

On Hyprland at 1.25 scale, starting the prototype beside Shibumi changed
the top reservation from 38 to 92 logical pixels. Stopping it restored 38.
The bar read the active workspace, Night Light status and PipeWire devices.
A headless Sway session used virtual audio devices and a simulated Night
Light command.

A separate Sway 1.12 test used software rendering and Qt 6.12.1. Omarchy
Quickshell `0.3.2.r7.g2b4501a-15` and Arch `0.3.2-1` gave the same results.

- Expanding a 150 × 36 pill to 320 × 200 left the tiled app at (0, 36)
  with a size of 1280 × 684. Clicks beside the panel reached the app.
- A second loader reported malformed QML while the previous widget stayed
  loaded. A valid replacement loaded successfully.
- A fresh URL for the entry file left an imported child [cached][cache].
  A fresh directory picked up both edits.

Check focus, click targets and panel reversals at different scale factors
on Hyprland. Measure idle power and [animation frame times][shape] on the
same machine with and without Pleat. CLI timings answer a separate question.

[hyprland]: https://quickshell.org/docs/v0.3.2/types/Quickshell.Hyprland/Hyprland/
[pipewire]: https://quickshell.org/docs/v0.3.2/types/Quickshell.Services.Pipewire/Pipewire/
[panel]: https://quickshell.org/docs/v0.3.2/types/Quickshell/PanelWindow/
[mask]: https://quickshell.org/docs/v0.3.2/types/Quickshell/QsWindow/
[layerqt]: https://archlinux.org/packages/extra/x86_64/layer-shell-qt/
[gtk]: https://gtk-rs.org/gtk4-rs/stable/latest/docs/gtk4/
[gtklayer]: https://wmww.github.io/gtk4-layer-shell/
[gtkframes]: https://docs.gtk.org/gtk4/method.Widget.add_tick_callback.html
[iced]: https://docs.rs/iced/latest/iced/widget/canvas/
[icedlayer]: https://docs.rs/iced_layershell/latest/iced_layershell/
[cache]: https://doc.qt.io/qt-6/qqmlengine.html
[shape]: https://doc.qt.io/qt-6/qml-qtquick-shapes-shape.html

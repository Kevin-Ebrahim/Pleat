# Choosing a toolkit for Pleat

**First native prototype.** Pleat runs as its own Quickshell process with
a Qt Quick interface. The Rust CLI validates YAML and resolves the
theme and widget definitions before starting the shell. Idle power and
recovery on Hyprland still need longer tests.

## Why run independently?

Pleat should start even if Omarchy's plugin registry changes or an optional
service is missing. Running separately lets Pleat own its widget catalogue
and reload cycle. It adds a process and still depends on compatible versions
of Quickshell and Qt.

Quickshell already exposes [Hyprland workspaces][hyprland] and
[PipeWire audio][pipewire]. Keep Omarchy-specific behaviour such as reading
the current palette and controlling Night Light behind optional integrations.
For the first test, leave Omarchy in charge of notifications and the tray.

## What the alternatives buy us

| Approach | Why consider it | What Pleat would have to own |
| --- | --- | --- |
| Standalone Quickshell + Qt Quick | [Edge panels][panel], [input masks][mask] and desktop services are already exposed to QML. | The widget contract, reliable reloads and compatibility testing across packaged builds. |
| Qt Quick + a C++ host with [LayerShellQt][layerqt] | Keep the same visual toolkit and control the QML engine directly. | Window setup, desktop service integrations and more of the loading machinery. Revisit if Quickshell limits us. |
| [Rust + GTK 4][gtk] with [GTK4 Layer Shell][gtklayer] | A good fit for conventional controls and a settings editor. | Custom drawing and [frame-by-frame animation][gtkframes] for the changing outline, plus an extension interface. |
| Rust + [Iced][iced] with [iced_layershell][icedlayer] | Direct control over drawing and application state in Rust. | The motion system, desktop services and a way to add rich widgets without rebuilding Pleat. |

Quickshell owns rendering and desktop services. The Rust CLI validates
configuration and starts Quickshell with a JSON snapshot. The running bar
uses the same executable to validate edits.

## How a configuration edit reaches the bar

The launcher and `./pleat check --json` use the same YAML reader and widget
catalogue. Each load records the layout, palette and widget paths it tried,
including missing local overrides. The catalogue can list unplaced widgets
without starting their commands. An invalid unplaced file shows up in
`./pleat widgets` and leaves the active layout alone.

Quickshell watches those paths. After 120 ms without another save it runs
one validation process. A failed attempt keeps the last valid settings
and watches both sets of paths, so creating a missing definition repairs
the layout. A newer save supersedes an in-flight check.

The QML model moves existing delegates when the order changes and updates
their settings in place. A change to the source, commands or polling interval
replaces that widget's provider. Removing Audio closes its panel. The
configuration revision counts accepted changes during this session.

## Hybrid widget model

**Decision.** Every widget has one definition. Pleat uses it to discover
the widget, offer layout and styling options, and populate the future
settings editor. Authors can combine three capabilities under the same
widget ID.

| Capability | What the author supplies | Night Light example |
| --- | --- | --- |
| Declarative controls | State, actions and settings for Pleat's standard controls | Show a moon icon, reflect the enabled state and toggle on click. |
| Custom interface | Trusted QML for a specialised view | Add a panel with an interactive colour temperature preview. |
| Background provider | A separate process that reports state or handles actions | Query a display service when there is no built-in integration. |

Adding a panel or provider must preserve the user's placement, colours
and click bindings. The author never edits a central widget list.

Pleat should time out a stalled provider and mark its data unavailable.
Custom QML runs inside the bar. A [Loader][loader] can report a syntax
error, but code blocking the [UI thread][thread] can still freeze the
whole bar. Keep slow work in providers.

### Custom panels

The native prototype resolves each widget to one state object. Its icon
and popup read that same object. A single popup host owns the animation,
header, input region, focus and dismissal. A switch and slider use the
standard panel. Audio supplies a native device picker.

To supply a custom body, set `popup: {qml: Reading.qml}` in a definition
or layout override. Paths are relative to the YAML file that names them.
Pleat passes the provider as the required `widget` property and sets the
body width. Give the body an implicit height.

```qml
import QtQuick

Item {
    required property var widget
    implicitHeight: 42
    Text {
        anchors.centerIn: parent
        text: parent.widget.active ? "Reading enabled" : "Reading paused"
        color: parent.widget.tones.ink
        font.family: parent.widget.tones.family
    }
    MouseArea {
        anchors.fill: parent
        onClicked: parent.widget.trigger()
    }
}
```

`widget.spec` holds the resolved settings. `widget.tones` supplies the
[panel palette and font](styling.md#popups). `widget.data` holds the latest
status object. `widget.refresh()` requests a new reading. A command widget
with a slider also exposes `hasValue`, `value` and `setValue(number)`.
Editing the referenced body reloads it in place. A missing file fails
configuration validation. QML syntax is checked at load time and a failed
load shows an error inside the panel. Only load code you trust.

## What we verified

The Islands prototype ran alongside Shibumi on Hyprland at 1.25 scale.
The top reservation changed from 38 to 92 logical pixels. It returned to
38 after stopping Pleat. The bar read the active workspace, Night Light
status and PipeWire devices. A separate headless Sway session used virtual
PipeWire nodes to test the meters, mute and device selection. A simulated
Night Light command let us test clicks without changing the display.

Run `cargo test --locked` for the CLI and configuration tests. They build
their own binary and run without a desktop session.

For the desktop integration tests, build the release binary first. The
suite uses Python 3.11+ with the standard library, Quickshell, Sway,
`swaymsg` and `grim`. Tests that need a missing tool are skipped.

```sh
cargo build --release --locked
python3 -B -m unittest discover -s tests -v
```

For an interactive check, run `./pleat`, open Audio, switch devices and
close it. Watch the neighbouring icons and the top of the tiled window.
Click beside the open panel to check that the application receives input.

### Earlier toolkit experiments

A temporary test used headless Sway 1.12, software rendering, Qt 6.12.1 and
two Quickshell executables on the same machine. Omarchy's
`0.3.2.r7.g2b4501a-15` and Arch's `0.3.2-1` gave the same results.

| Test | Observed result |
| --- | --- |
| Expand a 150 × 36 pill to 320 × 200 and collapse it, reserving 36 pixels. | The tiled app stayed at (0, 36) with a size of 1280 × 684 in all three states. |
| Click inside the expanded rectangle, then in the transparent area beside it. | The panel received the first click. The app underneath received the second. |
| Load a malformed widget in a second loader, then a valid one. | The loader reported the syntax error, the current widget stayed loaded and the valid replacement loaded successfully. |
| Change a nested component and reload the entry file with a new URL query. | The old child remained. Loading the whole widget from a fresh directory picked up the edit. |

For code updates, stage the whole widget in a new revision directory and
keep the working version until the replacement loads. Ordinary settings
changes should update properties directly. Account for [QML component
caching][cache] when testing repeated updates.

## What would change the recommendation?

1. Check the Audio split and rejoin on more displays. Try reversing it
   mid-animation. Check neighbouring controls, rounded edges, click targets
   and tiled windows at different scale factors.
2. Measure frame times and idle power against the same desktop without Pleat.
   [Changing paths can cost CPU time][shape]. Compare simpler transforms if
   the animation misses frames.
3. Add the widget without editing the host. Break its settings, stop its data
   provider and remove the Omarchy integration. Check that unrelated widgets
   stay usable and that recovery identifies the failing widget.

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
[loader]: https://doc.qt.io/qt-6/qml-qtquick-loader.html
[thread]: https://doc.qt.io/qt-6/qtquick-performance.html
[cache]: https://doc.qt.io/qt-6/qqmlengine.html
[shape]: https://doc.qt.io/qt-6/qml-qtquick-shapes-shape.html

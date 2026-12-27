# How Pleat works

The Rust CLI reads the layout and starts one Quickshell process. Qt Quick
draws the bar and its panels. See the [glossary](glossary.md) for the
terms used in both parts.

## From YAML to the screen

1. `src/launcher.rs` looks beside the executable for `config/` and `ui/`.
   For a checkout build in `target/<profile>/` it looks beside `Cargo.toml`.
   Keep `ui/shell.qml` and `ui/qmldir` together.
2. `src/config/document/yaml.rs` records the file and line of each field.
   `Document` keeps each value with its source through merges and list edits.
   `src/config/compose.rs` reads imports in order. Each file can reset
   inherited fields and edit lists in the layout built so far.
   The validator and the [editor schemas](configuration.md#get-completions-in-your-editor)
   share the field definitions in `src/config/schema/mod.rs`.
   Pleat checks field names, types and ranges in each fragment. After
   combining the files, it checks required fields, island IDs, widget
   placement and colour references. The layout resolver applies the theme
   and styles. The catalogue in `src/widgets/` resolves each instance's
   [custom settings](widgets.md#configure-a-widgets-settings) against its
   definition and expands command arguments before checking provider
   capabilities. Each widget receives its resolved values. `src/assets.rs`
   tracks local images and panels through symlinks.
3. The CLI serialises a snapshot with a path, sorted watch list and either
   a configuration or an error. The launch environment holds the first
   valid snapshot and the executable path. For the bar, the CLI adds a
   private runtime report. Later checks use the same executable with
   `check --json --runtime-report`. A bar using the bundled layout omits
   `--config` so it can pick up the first personal layout.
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

## Confirming a reload

`src/launcher/runtime.rs` finds the bar on the current display. The CLI
uses that instance ID and one four-second deadline for the whole operation.
It calls `requestReload` and polls `reloadResult` with the returned request ID.
A request identifies one attempt. The revision counts accepted changes.

`ui/LiveConfig.qml` keeps the accepted snapshot and the last 32 completed
requests. A rejected edit leaves the revision unchanged. If the validator
cannot start, the request fails. A later save can repair the layout without
changing either result. If the deadline expires, the CLI reports that it
could not confirm the outcome.

`src/config/runtime.rs` indexes providers by instance ID and records their
definitions and placements. The bar compares that index with the accepted
snapshot to report moved widgets and setting changes. The report carries
numeric values and declaration bounds as JSON text so JavaScript cannot
round them. If validation stops before the current declaration loads,
the CLI can show the last accepted constraints and labels them as such.
These details stay out of public `check --json` output.

## Previewing a widget

`widget check` and `widget preview` resolve the same standalone definition.
The settings resolver parses each `--set` argument against the declaration
and records its temporary origin. The preview passes the original arguments
to each validation attempt so a type or constraint edit takes effect on save.

The preview runs `ui/preview.qml` in its own Quickshell instance. On a save,
`LiveConfig` associates the changed files with that validation attempt.
The private `widget check --json --runtime-report` response carries the
effective snapshot and component URLs. On failure, the validator quotes
the offending line from the same buffer it parsed.

The preview process keeps its PID when it launches Quickshell. A child
process reads Quickshell logs and owns a private Unix socket.
`ui/PreviewFeedback.qml` sends revision and component events over that
socket, so Qt logging rules cannot suppress confirmations.

`ui/WidgetLoader.qml` compiles each preview component at its original
URL so relative imports work. Before it creates an instance, the reader
checks the file version against the accepted URL. This matters for a popup
first opened after a rejected save. The preview can report readiness once
the window and any eager activity are ready. Popups load on demand.

## Changing a widget package

`src/widgets/change.rs` uses the layout resolver to inspect the proposed
package in each available profile. For removal it inspects the installed
copy. The managed package list and detail commands use the same
reference query as removal. The resolver follows saved shortcuts once
per instance in each profile, so cycles terminate and aliases keep their
local meaning. It checks a definition on its own in every profile only if
no profile reaches it. Inspecting an unplaced widget adds no watches to
the bar.

`src/widgets/asset.rs` records QML and helper paths from the effective
widget settings even when the provider fails to load. `src/widgets/files.rs`
tracks the package directories each path crosses, including directories
it leaves through `..`. It reads the proposed package from staging and
uses the original filesystem path for lookups outside the change.

Pleat reads layouts, imports, profiles, theme files and linked definitions
from disk. Pleat blocks changes to these inputs because the validation
results would no longer describe the layout.

`src/widget/tree.rs` reads the same files, directories and permission bits
for the receipt and the file comparison. Only a ready plan in
`src/widget/distribution.rs` can publish a change. It holds the directory
lock and rechecks the installed files and receipt just before the atomic
rename. The lock coordinates Pleat commands. External editors can still
write during that final check or before the rename.

## UI components

Each built-in widget keeps its provider and panel together under
`ui/widgets/`. Shared controls live in `ui/components/`, bar layout in
`ui/bar/` and popup handling in `ui/popup/`.

[WidgetProvider](../ui/widgets/WidgetProvider.qml) chooses the provider and
any specialised controls for the bar. [StatusWidget](../ui/widgets/StatusWidget.qml)
draws the standard pill and handles its bindings. A tray adds pins beside
the pill. A group of resource meters replaces it.

### Popup lifetime

A built-in panel can declare `property bool presented: false`.
[PopupPage](../ui/popup/PopupPage.qml) sets it while the host is open
and owns that page. Stop panel work when it turns false. Pleat keeps
the outgoing controls alive so it can reverse the animation. Notifications
starts a fresh reader on each opening so a late reply cannot mark messages
as seen after dismissal.

Use `enabled` for input. A panel can start loading while it is still too
faint to click. Pass the `byPointer` argument from `PanelButton.activated`
to actions that animate on click. Keyboard and accessibility actions
pass false. Providers receive the same argument in `onActionRequested`.

An ordinary click toggles the configured popup. `PopupHost.open` takes
a destination widget and an optional anchor. Pinned apps and rain alerts
request the built-in panel with `native: true`. Once the tray grid is open,
its panel handles menu navigation locally. If a timer opened the tray,
the menu and grid both stay anchored to the timer. Clicking a pin in
the bar gives the popup a new anchor.

A panel's `handleEscape()` returns true when it handles the key. Media
cancels a queue drag before leaving the queue. On return,
[PanelFocus](../ui/components/PanelFocus.qml) restores keyboard focus
to the initiating control if it is still available. Otherwise it focuses
the panel. An unhandled Escape dismisses the popup.

### Built-in activities

For a built-in activity, set `activityActive` and `compactPanel` on
[`WidgetState`](../ui/widgets/WidgetState.qml). Supply `activityText` beside
the widget icon or use an `activityIndicator` component such as the
[waveform](../ui/widgets/media/MediaWave.qml). Define the shortcut's
label, icon, optional text and action in the provider. See
[`TimerState`](../ui/widgets/time/TimerState.qml) for an example.
[`ActivityModel`](../ui/bar/ActivityModel.qml) fills vacancies by descending
`activityPriority`, then YAML order. The CLI checks eligible sources in
`src/widgets/mod.rs`.

Register QML types in `ui/qmldir`. When a nested file uses another Pleat
type, import the UI root (`import ".."` or `import "../.."`), even for
types in the same folder. Quickshell can miss these at runtime even when
`qmllint` passes.

## Verify a change

Run `scripts/verify` from the repository root. If another worktree of the
same clone is running verification, the script waits for it to finish.
You can still run individual tests while you wait.

Run the script as a regular user. It packs tracked files from the working
tree, so stage new resources before running the check.

In addition to the [build tools](installation.md#build-from-source), install
`flock`, GNU tar, Qt 6 `qmllint`, Quickshell, Python 3.11 or newer and
`fastjsonschema` (`python-fastjsonschema` on Arch).

The desktop tests use the following tools.

| Tests | Requirements |
| --- | --- |
| Headless desktop | Sway, `swaymsg`, `wtype`, `grim`, Adwaita and DejaVu fonts |
| Media players | `dbus-daemon` and PyGObject for a private session bus and simulated players |
| Microphone and camera | PipeWire with audio tools, WirePlumber and GStreamer with the PipeWire plugin and `videotestsrc` |
| Quick Access | FFmpeg, `wl-clipboard`, Qt image formats and Qt Multimedia with its FFmpeg backend |

The script extracts the archive in a temporary directory. It checks
local links, example paths and complete YAML examples against that copy.
After building, run `python3 scripts/check-docs.py` for just the
documentation checks in the checkout.

The headless desktop tests run against the archive with four workers by default.
To run one test at a time, use `PLEAT_TEST_WORKERS=1 scripts/verify`.
A successful run leaves the archive and SHA-256 checksum in `target/dist/`.

GitHub runs verification on pull requests, pushes to main and version tags
starting with `v`. A new push to a pull request cancels its previous run.
Only pull requests and main reuse cached Rust dependencies.

The build job runs `scripts/verify --package-only` once. Three parallel
jobs check the archive checksum and run separate parts of the desktop
suite against that build, each with four workers. All three must pass
before GitHub can publish the archive.

## Publish a release

The guides on `main` describe the current checkout. When a change needs
a newer build, mention it in the README's version note and link to the
last release's README on GitHub. Before tagging, point that link at the
new tag and remove the note about features the release now includes.
The archive ships the README, guides and examples from the same commit.

Set the version in `Cargo.toml` and update `Cargo.lock` before tagging.
A stable tag such as `v0.1.0` must match the output of `./pleat --version`.
When you push the tag, GitHub Actions verifies the build and publishes the
tested archive and checksum to GitHub Releases. Only the release job has
write access. If verification fails, download the log for the failed job.

After publication, a separate job installs the previous stable release and
runs `pleat update`. It checks that the new version loads a custom layout
and that uninstalling Pleat preserves the file. If this check fails, the
release is already public.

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

//@ pragma StateDir $BASE/pleat
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
// Quickshell watches imported directories but doesn't follow paths in qmldir.
import "bar"
import "popup"
import "widgets"

ShellRoot {
    // An older checkout can hot-reload after a newer bar has taken over.
    FileView {
        readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") || ""
        path: runtime && !LiveConfig.preview ? runtime + "/pleat-osd-" + encodeURIComponent(Quickshell.env("WAYLAND_DISPLAY")) : ""
        printErrors: false
        blockLoading: true
        atomicWrites: true
        Component.onCompleted: {
            const started = Quickshell.launchTime.getTime()
            const previous = Number(text().split(" ")[0]) || 0
            if (path && started > previous)
                setText(started + " " + Quickshell.instanceId)
        }
    }

    // Quickshell creates this window even though its Qt metadata marks it abstract.
    PanelWindow { // qmllint disable uncreatable-type
        id: panel
        Component.onCompleted: if (LiveConfig.preview) {
            LiveConfig.feedback.windowReady = true
            LiveConfig.feedback.confirm()
        }
        anchors { top: true; left: true; right: true }
        WlrLayershell.namespace: LiveConfig.preview ? "pleat-preview" : "pleat"
        // Exclusive keyboard focus cancels Hyprland's grab and dismisses the popup.
        // Never request it while the popup grab is active.
        readonly property bool useFocusGrab: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
        readonly property bool calendarOpen: panel.popup.opened && panel.popup.widget?.spec.source === "calendar"
        readonly property bool windowActive: bar.Window.active
        property bool requestKeyboard: false
        onCalendarOpenChanged: requestKeyboard = calendarOpen && !useFocusGrab && !windowActive
        onWindowActiveChanged: {
            if (windowActive) requestKeyboard = false
            else bar.navigating = false
        }
        // Only a deliberate keyboard invocation may focus the resting bar.
        WlrLayershell.keyboardFocus: !panel.popup.opened && !bar.navigating ? WlrKeyboardFocus.None
            : requestKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        color: "transparent"
        exclusiveZone: LiveConfig.preview ? 0 : Style.top + Style.diameter + 8
        // Resizing the layer makes Hyprland scale the entire bar between frames.
        // Animate inside a stable window. Only the bar and open popup take input.
        implicitHeight: screen.height

        mask: bar.input

        // Keep the focus grab while the outgoing surface folds back to its trigger.
        property PopupHost popup: side
        PopupTravel { id: travelMotion; sideHost: side; islandHost: island }
        component Host: PopupHost {
            motion: travelMotion
            id: parentHost
            onOpenedChanged: {
                if (!opened) return
                const previous = panel.popup
                panel.popup = parentHost
                if (previous !== parentHost) previous.dismiss(instant, true)
                if (bar.navigating) {
                    panel.requestKeyboard = false
                    bar.navigating = false
                }
            }
            // When joined, the island paints the surface behind the controls.
            z: joined ? 2 : 0
            clockFill: bar.clockFill
            clockSpace: bar.clockSpace
            clockMinimum: bar.clockMinimum
            clockWidth: bar.clockWidth
            maxHeight: Math.max(120, panel.screen.height - Style.top - Style.diameter - 40)
            edge: bar.x
            barScale: bar.scale
            origin: anchor ? bar.x + (anchor.x + anchor.popupCenter) * bar.scale : 0
        }
        component Shadow: PopupShadow {
            required property PopupHost surface
            options: surface.options
            anchors.fill: surface.joined ? null : surface
            visible: !Style.reduced && surface.visible && !surface.joined && opacity > 0
            opacity: surface.joined ? 0 : surface.moving ? (surface.islandSurface ? 0 : surface.opacity * travelMotion.sideBlend)
                : surface.opacity * Math.max(0, surface.extent * 2 - 1)
            radius: surface.joined ? 0 : surface.radius
        }
        FocusSurface {
            BarLayout {
                id: bar
                onNavigatingChanged: if (!panel.popup.opened) panel.requestKeyboard = navigating && !panel.windowActive
                z: 1
                host: panel.popup
                sideHost: side
                islandHost: island
                monitor: Hyprland.monitorFor(panel.screen)
            }

            Shadow { surface: side }
            Shadow { surface: island }
            Host { id: side; peer: island }
            Host { id: island; islandSurface: true; peer: side }
        }
        HyprlandFocusGrab {
            windows: [panel]
            active: panel.popup.opened && panel.useFocusGrab
            onCleared: panel.popup.dismiss()
        }

        IpcHandler {
            target: "pleat"
            function togglePopup(id: string): void { side.toggle(bar.findWidget(id)) }
            function toggleAudio(): void {
                const spec = LiveConfig.config.widgets.find(w => w.source === "audio")
                if (spec) togglePopup(spec.id)
            }
            function focusIsland(): void { bar.focusIsland() }
            function showOsd(kind: string, percent: int, deadline: string): string {
                const microphone = kind === "microphone" || kind === "microphone-muted"
                if (!(Date.now() < Number(deadline)) || percent < 0 || percent > 100
                        || (!microphone && !["audio", "muted", "brightness"].includes(kind))) return "fallback"
                const widget = bar.adjustmentTarget(kind === "brightness" ? "brightness" : "audio")
                const available = panel.visible && (kind !== "brightness" || widget?.data?.percent != null)
                const muted = kind === "muted" || kind === "microphone-muted"
                const target = available ? widget : null
                const shown = microphone
                    ? bar.islandFeedback.showStatus(target, "Mic", muted ? "Muted" : "On",
                        (widget as AudioState)?.capture.microphoneIcon(muted),
                        muted ? Style.muted : Style.palette.orange)
                    : bar.islandFeedback.show(target, percent, muted)
                return shown ? "shown" : "fallback"
            }
            function volumeUp(): void { bar.adjustmentTarget("audio")?.adjust(1) }
            function volumeDown(): void { bar.adjustmentTarget("audio")?.adjust(-1) }
            function toggleMute(): void { bar.adjustmentTarget("audio")?.trigger() }
            function brightnessUp(): void { bar.adjustmentTarget("brightness")?.adjust(1) }
            function brightnessDown(): void { bar.adjustmentTarget("brightness")?.adjust(-1) }
            function reload(): void { LiveConfig.reload() }
            function requestReload(): string { return LiveConfig.request() }
            function reloadResult(request: string): string { return LiveConfig.result(request) }
            function summary(): string {
                const c = LiveConfig.config
                const saved = LiveConfig.snapshot
                return JSON.stringify({path: saved.path, revision: LiveConfig.revision,
                    profile: c.profile ?? "base", error: LiveConfig.diagnostic || LiveConfig.error, screen: panel.screen.name,
                    count: Object.keys(saved.instances ?? LiveConfig.instances(saved)).length,
                    launch: Quickshell.env("PLEAT_LAUNCH")})
            }
            function status(): string {
                const widgets = []
                let audio = {}
                for (const widget of bar.buttons) {
                    const command = widget.provider as CommandState
                    if (widget.spec.source === "audio") audio = widget.provider.data
                    const battery = widget.provider as BatteryState
                    const brightness = widget.provider as BrightnessState
                    const bluetooth = widget.provider as BluetoothState
                    const media = widget.provider as MediaState
                    const weather = widget.provider as WeatherState
                    const network = widget.provider as NetworkState
                    const notifications = widget.provider as NotificationsState
                    widgets.push({id: widget.spec.id, visible: widget.visible, active: widget.active,
                                  icon: widget.displayedIcon, failed: widget.failed,
                                  brightness: brightness?.data, battery: battery?.data,
                                  bluetooth: bluetooth?.data, network: network?.data,
                                  media: media?.data, resources: (widget.provider as ResourceState)?.data,
                                  weather: weather?.data,
                                  aiUsage: (widget.provider as AiUsageState)?.data,
                                  notifications: notifications?.data,
                                  tray: (widget.provider as TrayState)?.data,
                                  selection: command?.selection ? command.selected : undefined,
                                  value: command?.hasValue ? command.value : undefined})
                }
                return JSON.stringify(Object.assign({
                    config: {path: LiveConfig.snapshot.path, revision: LiveConfig.revision, error: LiveConfig.error},
                    screen: panel.screen.name, workspace: bar.workspace, layout: bar.describe(), widgets,
                    activities: bar.describeActivities(),
                    popup: panel.popup.opened ? panel.popup.owner?.spec.id : null,
                    audio: panel.popup.opened && panel.popup.owner?.spec.source === "audio"
                }, audio))
            }
        }
    }
}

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
        path: runtime ? runtime + "/pleat-osd-" + encodeURIComponent(Quickshell.env("WAYLAND_DISPLAY")) : ""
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
        anchors { top: true; left: true; right: true }
        WlrLayershell.namespace: "pleat"
        // Exclusive keyboard focus cancels Hyprland's grab and dismisses the popup.
        // Never request it while the popup grab is active.
        readonly property bool useFocusGrab: !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
        readonly property bool calendarOpen: popup.opened && popup.widget?.spec.source === "calendar"
        readonly property bool windowActive: bar.Window.active
        property bool requestKeyboard: false
        onCalendarOpenChanged: requestKeyboard = calendarOpen && !useFocusGrab && !windowActive
        onWindowActiveChanged: {
            if (windowActive) requestKeyboard = false
            else bar.navigating = false
        }
        // Only a deliberate keyboard invocation may focus the resting bar.
        WlrLayershell.keyboardFocus: !popup.opened && !bar.navigating ? WlrKeyboardFocus.None
            : requestKeyboard ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        color: "transparent"
        exclusiveZone: Style.top + Style.diameter + 8
        // Resizing the layer makes Hyprland scale the entire bar between frames.
        // Animate inside a stable window. Only the bar and open popup take input.
        implicitHeight: screen.height

        mask: bar.input

        BarLayout {
            id: bar
            onNavigatingChanged: if (!popup.opened) panel.requestKeyboard = navigating && !panel.windowActive
            z: 1
            host: popup
            monitor: Hyprland.monitorFor(panel.screen)
        }

        PopupShadow {
            options: popup.options
            anchors.fill: popup.joined ? null : popup
            visible: !Style.reduced && popup.visible && !popup.joined && opacity > 0
            opacity: popup.joined ? 0 : popup.opacity * Math.max(0, popup.fold * 2 - 1)
            radius: popup.joined ? 0 : popup.radius
        }
        PopupHost {
            id: popup
            onOpenedChanged: if (opened && bar.navigating) {
                panel.requestKeyboard = false
                bar.navigating = false
            }
            // When joined, the island paints the surface behind the controls.
            z: joined ? 2 : 0
            clockSpace: bar.clockSpace
            clockMinimum: bar.clockMinimum
            clockWidth: bar.clockWidth
            maxHeight: Math.max(120, panel.screen.height - Style.top - Style.diameter - 40)
            edge: bar.x
            barScale: bar.scale
            origin: anchor ? bar.x + (anchor.x + anchor.iconCenter) * bar.scale : 0
        }
        HyprlandFocusGrab {
            windows: [panel]
            active: popup.opened && panel.useFocusGrab
            onCleared: popup.dismiss()
        }

        IpcHandler {
            target: "pleat"
            function togglePopup(id: string): void { popup.toggle(bar.findWidget(id)) }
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
                        (widget as AudioState)?.capture.microphoneIcon(muted))
                    : bar.islandFeedback.show(target, percent, muted)
                return shown ? "shown" : "fallback"
            }
            function volumeUp(): void { bar.adjustmentTarget("audio")?.adjust(1) }
            function volumeDown(): void { bar.adjustmentTarget("audio")?.adjust(-1) }
            function toggleMute(): void { bar.adjustmentTarget("audio")?.trigger() }
            function brightnessUp(): void { bar.adjustmentTarget("brightness")?.adjust(1) }
            function brightnessDown(): void { bar.adjustmentTarget("brightness")?.adjust(-1) }
            function reload(): void { LiveConfig.reload() }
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
                    const network = widget.provider as NetworkState
                    const notifications = widget.provider as NotificationsState
                    widgets.push({id: widget.spec.id, visible: widget.visible, active: widget.active,
                                  icon: widget.displayedIcon, failed: widget.failed,
                                  brightness: brightness?.data, battery: battery?.data,
                                  bluetooth: bluetooth?.data, network: network?.data,
                                  media: media?.data,
                                  notifications: notifications?.data,
                                  selection: command?.selection ? command.selected : undefined,
                                  value: command?.hasValue ? command.value : undefined})
                }
                return JSON.stringify(Object.assign({
                    config: {path: LiveConfig.snapshot.path, revision: LiveConfig.revision, error: LiveConfig.error},
                    screen: panel.screen.name, workspace: bar.workspace, layout: bar.describe(), widgets,
                    activities: bar.describeActivities(),
                    popup: popup.opened ? popup.owner?.spec.id : null,
                    audio: popup.opened && popup.owner?.spec.source === "audio"
                }, audio))
            }
        }
    }
}

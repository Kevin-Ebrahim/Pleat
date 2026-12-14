pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    // Quickshell creates this window even though its Qt metadata marks it abstract.
    PanelWindow { // qmllint disable uncreatable-type
        id: panel
        anchors { top: true; left: true; right: true }
        WlrLayershell.namespace: "pleat"
        WlrLayershell.keyboardFocus: popup.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"
        exclusiveZone: Style.top + Style.diameter + 8
        // Resizing the layer makes Hyprland scale the entire bar between frames.
        // Animate inside a stable window. Only the bar and open popup take input.
        implicitHeight: screen.height

        mask: bar.input

        BarLayout {
            id: bar
            z: 1
            host: popup
            monitor: Hyprland.monitorFor(panel.screen)
        }

        PopupShadow {
            options: popup.options
            anchors.fill: popup
            visible: !Style.reduced && popup.visible && !popup.joined && opacity > 0
            opacity: popup.opacity * Math.max(0, popup.fold * 2 - 1)
            radius: popup.radius
        }
        PopupHost {
            id: popup
            // When joined, the island paints the surface behind the controls.
            z: joined ? 2 : 0
            clockSpace: bar.clockSpace
            clockWidth: bar.clockWidth
            maxHeight: Math.max(120, panel.screen.height - Style.top - Style.diameter - 40)
            edge: bar.x
            barScale: bar.scale
            origin: bar.x + bar.scale * (trigger ? trigger.x + trigger.width / 2
                                                  : owner ? owner.x + owner.iconCenter : 0)
        }
        HyprlandFocusGrab {
            windows: [panel]
            active: popup.opened && !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
            onCleared: popup.dismiss()
        }

        IpcHandler {
            target: "pleat"
            function togglePopup(id: string): void { popup.toggle(bar.findWidget(id)) }
            function toggleAudio(): void {
                const spec = LiveConfig.config.widgets.find(w => w.source === "audio")
                if (spec) togglePopup(spec.id)
            }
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
                    popup: popup.opened ? popup.owner?.spec.id : null,
                    audio: popup.opened && popup.owner?.spec.source === "audio"
                }, audio))
            }
        }
    }
}

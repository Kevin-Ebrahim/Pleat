pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    PanelWindow {
        id: panel
        anchors { top: true; left: true; right: true }
        WlrLayershell.namespace: "pleat"
        WlrLayershell.keyboardFocus: popup.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"
        exclusiveZone: Style.top + Style.diameter + 8
        // Leave room for the standard panels without resizing the surface mid-animation.
        implicitHeight: Style.top + Style.diameter + 10 + Math.max(274, popup.surfaceHeight)
                        + Math.max(28, (popup.options.shadow_blur ?? 24) + (popup.options.shadow_offset ?? 9))

        function findWidget(id) {
            for (let i = 0; i < buttons.count; i++) {
                const button = buttons.itemAt(i) as StatusWidget
                if (button.spec.id === id) return button
            }
            return null
        }

        function syncWidgets() {
            widgetModel.sync(LiveConfig.config.widgets)
            if (popup.owner && (findWidget(popup.owner.spec.id) !== popup.owner || !popup.owner.spec.popup))
                popup.dismiss()
        }

        WidgetModel { id: widgetModel }
        Component.onCompleted: syncWidgets()
        Connections {
            target: LiveConfig
            function onConfigChanged() { panel.syncWidgets() }
        }

        // Only the painted islands and the unfolding surface accept input.
        mask: Region {
            Region { item: workspaces; radius: workspaces.radius }
            Region { item: clock; radius: clock.radius }
            Region {
                x: tray.x; y: tray.y
                width: row.width > 0 ? tray.width : 0
                height: tray.height; radius: tray.radius
            }
            Region {
                x: popup.x; y: popup.y
                width: popup.visible && popup.opacity > 0 ? popup.width : 0
                height: popup.height; radius: popup.radius
            }
        }

        Workspaces {
            id: workspaces
            x: Style.edge; y: Style.top
            monitor: Hyprland.monitorFor(panel.screen)
        }

        Surface {
            id: clock
            skin: Style.bar.clock ?? ({})
            anchors.horizontalCenter: parent.horizontalCenter
            y: Style.top
            width: skin.padding === undefined ? Math.max(86, clockLabel.implicitWidth + 40)
                                              : clockLabel.implicitWidth + 2 * skin.padding
            height: Style.diameter
            SystemClock { id: time; precision: SystemClock.Minutes }
            Text {
                id: clockLabel
                anchors.centerIn: parent
                text: Qt.formatTime(time.date, "HH:mm")
                color: clock.skin.color ?? Style.ink
                font.family: clock.skin.font ?? Style.family
                font.pixelSize: clock.skin.font_size ?? 15
                font.weight: clock.skin.font_weight ?? Font.Bold
                font.letterSpacing: clock.skin.letter_spacing ?? 0
            }
        }

        Surface {
            id: tray
            skin: Style.island
            // The panel unfolds behind its trigger, which stays clickable.
            z: 1
            anchors.right: parent.right
            anchors.rightMargin: Style.edge
            y: Style.top
            width: row.width + 2 * row.x
            height: Style.diameter
            painted: row.width > 0
            Row {
                id: row
                x: tray.skin.padding ?? 9
                spacing: tray.skin.gap ?? 0
                Repeater {
                    id: buttons
                    model: widgetModel
                    delegate: StatusWidget {
                        id: slot
                        required property string definition
                        spec: JSON.parse(definition)
                        popupOpen: popup.opened && popup.owner === slot
                        page: PopupPage {
                            parent: popup.viewport
                            widget: slot.provider
                            selected: popup.owner === slot
                            hostX: popup.x
                            transfer: popup.transfer
                            width: Math.min(options.width ?? 322, popup.maxWidth) - 42
                            height: Math.min(options.height ?? implicitHeight, popup.maxHeight)
                        }
                        onPopupRequested: popup.toggle(slot)
                        onVisibleChanged: if (!visible && popup.owner === slot) popup.dismiss()
                    }
                }
            }
        }

        RectangularShadow {
            anchors.fill: popup
            visible: popup.visible && opacity > 0
            opacity: popup.opacity * Math.max(0, popup.fold * 2 - 1)
            radius: popup.radius
            offset: Qt.vector2d(0, popup.options.shadow_offset ?? 9)
            blur: popup.options.shadow_blur ?? 24
            color: popup.options.shadow_color ?? "#33000000"
        }
        PopupHost {
            id: popup
            maxHeight: Math.max(120, panel.screen.height - Style.top - Style.diameter - 40)
            origin: owner ? tray.x + row.x + owner.x + owner.iconCenter : 0
        }
        HyprlandFocusGrab {
            windows: [panel]
            active: popup.opened && !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
            onCleared: popup.dismiss()
        }

        IpcHandler {
            target: "pleat"
            function togglePopup(id: string): void { popup.toggle(panel.findWidget(id)) }
            function toggleAudio(): void {
                const spec = LiveConfig.config.widgets.find(w => w.source === "audio")
                if (spec) togglePopup(spec.id)
            }
            function reload(): void { LiveConfig.reload() }
            function status(): string {
                const widgets = []
                let audio = {}
                for (let i = 0; i < buttons.count; i++) {
                    const widget = buttons.itemAt(i) as StatusWidget
                    const command = widget.provider as CommandState
                    if (widget.spec.source === "audio") audio = widget.provider.data
                    const battery = widget.provider as BatteryState
                    widgets.push({id: widget.spec.id, visible: widget.visible, active: widget.active,
                                  icon: widget.displayedIcon, failed: widget.failed,
                                  battery: battery?.data, selection: command?.selection ? command.selected : undefined,
                                  value: command?.hasValue ? command.value : undefined})
                }
                return JSON.stringify(Object.assign({
                    config: {path: LiveConfig.snapshot.path, revision: LiveConfig.revision, error: LiveConfig.error},
                    screen: panel.screen.name, workspace: workspaces.current, widgets,
                    popup: popup.opened ? popup.owner?.spec.id : null,
                    audio: popup.opened && popup.owner?.spec.source === "audio"
                }, audio))
            }
        }
    }
}

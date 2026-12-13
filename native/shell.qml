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
        WlrLayershell.keyboardFocus: audio.opened ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        color: "transparent"
        exclusiveZone: Style.top + Style.diameter + 8
        implicitHeight: Style.top + Style.diameter + 10 + audio.fullHeight + 28
        property StatusWidget slot: null

        function syncWidgets() {
            const specs = LiveConfig.config.widgets
            const index = specs.findIndex(w => w.source === "audio")
            if (index < 0 || specs[index].id !== slot?.spec.id) audio.opened = false
            widgetModel.sync(specs)
            slot = index < 0 ? null : buttons.itemAt(index)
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
                width: tray.visible ? tray.width : 0
                height: tray.height; radius: tray.radius
            }
            Region {
                x: audio.x; y: audio.y
                width: audio.visible && audio.opacity > 0 ? audio.width : 0
                height: audio.height; radius: audio.radius
            }
        }

        Workspaces {
            id: workspaces
            x: Style.edge; y: Style.top
            monitor: Hyprland.monitorFor(panel.screen)
        }

        Rectangle {
            id: clock
            anchors.horizontalCenter: parent.horizontalCenter
            y: Style.top
            width: 86; height: Style.diameter
            radius: height / 2
            color: Style.paper
            SystemClock { id: time; precision: SystemClock.Minutes }
            Text {
                anchors.centerIn: parent
                text: Qt.formatTime(time.date, "HH:mm")
                color: Style.ink
                font.family: Style.family
                font.pixelSize: 15
                font.bold: true
            }
        }

        Rectangle {
            id: tray
            anchors.right: parent.right
            anchors.rightMargin: Style.edge
            y: Style.top
            width: row.width + 18
            visible: row.width > 0
            height: Style.diameter
            radius: height / 2
            color: Style.paper
            Row {
                id: row
                x: 9
                Repeater {
                    id: buttons
                    model: widgetModel
                    delegate: StatusWidget {
                        required property string definition
                        spec: JSON.parse(definition)
                        split: audio.opened && !Style.reduced
                    }
                }
            }
        }

        RectangularShadow {
            anchors.fill: audio
            visible: audio.visible && opacity > 0
            opacity: audio.opacity * Math.max(0, audio.fold * 2 - 1)
            radius: audio.radius
            offset: Qt.vector2d(0, 9)
            blur: 24
            color: "#33000000"
        }
        AudioPanel {
            id: audio
            visible: !!panel.slot
            spec: panel.slot?.spec ?? ({})
            // The right edge stays fixed as the empty slot closes behind the speaker.
            origin: panel.slot ? tray.x + row.x + panel.slot.x + panel.slot.width - Style.diameter / 2 : 0
            focus: opened
            Keys.onEscapePressed: opened = false
        }
        // With reduced motion the trigger stays in its slot and the panel fades below it.
        MouseArea {
            visible: Style.reduced && !!panel.slot
            x: audio.origin - width / 2
            y: Style.top
            width: Style.diameter; height: width
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) audio.output.toggleMute()
                else audio.opened = !audio.opened
            }
            onWheel: wheel => audio.output.setVolume(audio.output.level / 100 + wheel.angleDelta.y / 2400)
            Glyph {
                anchors.centerIn: parent
                opacity: audio.spec.opacity ?? 1
                icon: audio.spec.icon ?? audio.output.icon
                fallback: audio.spec.fallback ?? "Vol"
                size: audio.spec.size ?? 18
                tint: audio.opened || parent.containsMouse || audio.output.muted
                      ? audio.spec.active_color ?? Style.accent : audio.spec.color ?? Style.ink
            }
        }
        HyprlandFocusGrab {
            windows: [panel]
            active: audio.opened && !!Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE")
            onCleared: audio.opened = false
        }

        IpcHandler {
            target: "pleat"
            function toggleAudio(): void { if (panel.slot) audio.opened = !audio.opened }
            function reload(): void { LiveConfig.reload() }
            function status(): string {
                const widgets = []
                for (let i = 0; i < buttons.count; i++) {
                    const widget = buttons.itemAt(i) as StatusWidget
                    widgets.push({id: widget.spec.id, visible: widget.visible, active: widget.active, failed: widget.failed})
                }
                return JSON.stringify({
                    config: {path: LiveConfig.snapshot.path, revision: LiveConfig.revision, error: LiveConfig.error},
                    screen: panel.screen.name, workspace: workspaces.current, widgets,
                    audio: audio.opened, output: audio.output.level, input: audio.input.level,
                    muted: audio.output.muted, outputs: audio.output.devices.length, inputs: audio.input.devices.length
                })
            }
        }
    }
}

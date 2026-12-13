pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io

Rectangle {
    id: root
    required property var monitor
    readonly property int current: monitor?.activeWorkspace?.id ?? 0
    readonly property var ids: {
        const base = current > 0 ? Math.floor((current - 1) / 10) * 10 : 0
        const result = [1, 2, 3, 4, 5].map(n => n + base)
        for (const ws of Hyprland.workspaces.values) {
            if (ws.id > 0 && ws.monitor === monitor && !result.includes(ws.id)) result.push(ws.id)
        }
        return result.sort((a, b) => a - b)
    }
    width: row.width + 10
    height: Style.diameter
    color: Style.paper
    radius: height / 2

    // Hyprland 0.54 prints "Invalid dispatcher" for Lua expressions but exits zero.
    Process {
        id: dispatch
        property int target
        command: ["hyprctl", "dispatch", 'hl.dsp.focus({ workspace = "' + target + '" })']
        stdout: StdioCollector { id: reply }
        onExited: code => {
            if (code !== 0 || reply.text.trim() === "Invalid dispatcher")
                Hyprland.dispatch("workspace " + target)
        }
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 3
        Repeater {
            model: root.ids
            delegate: Rectangle {
                id: chip
                required property int modelData
                readonly property bool current: modelData === root.current
                width: 26; height: 26; radius: 13
                color: current ? Style.accent : pointer.containsMouse ? Style.line : "transparent"
                Text {
                    anchors.centerIn: parent
                    font.family: Style.family
                    font.pixelSize: 14
                    font.bold: chip.current
                    text: chip.modelData
                    color: chip.current ? Style.paper : Style.muted
                }
                MouseArea {
                    id: pointer
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (dispatch.running || chip.current) return
                        dispatch.target = chip.modelData
                        dispatch.running = true
                    }
                }
            }
        }
    }
}

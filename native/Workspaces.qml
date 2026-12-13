pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io

Surface {
    id: root
    skin: Style.bar.workspaces ?? ({})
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
    width: row.width + 2 * (skin.padding ?? 5)
    height: Style.diameter

    function labelFont(weight) {
        return Qt.font({
            family: skin.font ?? Style.family,
            pixelSize: skin.font_size ?? 14,
            weight: skin.font_weight ?? weight,
            letterSpacing: skin.letter_spacing ?? 0
        })
    }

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
        spacing: root.skin.gap ?? 3
        Repeater {
            model: root.ids
            delegate: Rectangle {
                id: chip
                required property int modelData
                readonly property bool current: modelData === root.current
                width: Math.max(height, Math.max(normal.advanceWidth, bold.advanceWidth) + 6)
                height: Math.max(26, (root.skin.font_size ?? 14) + 6)
                radius: Math.min(height / 2, root.radius)
                color: current ? root.skin.active_color ?? Style.accent : pointer.containsMouse ? Style.line : "transparent"
                TextMetrics { id: normal; text: chip.modelData; font: root.labelFont(Font.Normal) }
                TextMetrics { id: bold; text: chip.modelData; font: root.labelFont(Font.Bold) }
                Text {
                    anchors.centerIn: parent
                    font: chip.current ? bold.font : normal.font
                    text: chip.modelData
                    color: chip.current ? Style.paper : root.skin.color ?? Style.muted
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

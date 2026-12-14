pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import ".."

Item {
    id: root
    readonly property var skin: Style.bar.workspaces ?? ({})
    readonly property string indicator: skin.indicator ?? "numbers"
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
                width: root.indicator === "numbers"
                       ? Math.max(height, normal.advanceWidth + 6, bold.advanceWidth + 6) : 20
                height: Math.max(26, (root.skin.font_size ?? 14) + 6)
                radius: Math.min(height / 2, root.skin.radius ?? height / 2)
                color: current && root.indicator === "numbers" ? root.skin.active_color ?? Style.accent
                       : pointer.containsMouse ? Style.line : "transparent"
                Rectangle {
                    anchors.centerIn: parent
                    visible: root.indicator !== "numbers"
                    height: root.indicator === "dots" ? 6 : 4
                    width: chip.current ? 16 : root.indicator === "dots" ? 6 : 10
                    radius: height / 2
                    color: chip.current ? root.skin.active_color ?? Style.accent : root.skin.color ?? Style.muted
                    Behavior on width {
                        enabled: !Style.reduced
                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                    }
                }
                TextMetrics { id: normal; text: chip.modelData; font: root.labelFont(Font.Normal) }
                TextMetrics { id: bold; text: chip.modelData; font: root.labelFont(Font.Bold) }
                Text {
                    visible: root.indicator === "numbers"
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
                    Accessible.name: "Workspace " + chip.modelData
                    Accessible.role: Accessible.Button
                    Accessible.onPressAction: activate()
                    onClicked: activate()
                    function activate() {
                        if (dispatch.running || chip.current) return
                        dispatch.target = chip.modelData
                        dispatch.running = true
                    }
                }
            }
        }
    }
}

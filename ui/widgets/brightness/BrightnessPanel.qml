pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    spacing: 15
    Component.onCompleted: stateSource.expanded = true
    Component.onDestruction: if (stateSource) stateSource.expanded = false

    component Channel: Column {
        id: row
        required property Backlight light
        readonly property bool stepped: light.keyboard && light.maximum <= 4
        readonly property string title: light.keyboard ? "Keyboard" : "Display"
        readonly property var presets: {
            const max = light.maximum
            if (!light.available) return []
            if (light.keyboard) {
                if (!stepped) return []
                const labels = max === 1 ? ["Off", "On"] : max === 2 ? ["Off", "Low", "High"]
                    : max === 3 ? ["Off", "Low", "Mid", "High"] : ["Off", "1", "2", "3", "4"]
                return labels.map((label, level) => ({label, level}))
            }
            const percentages = [10, 25, 50, 75, 100]
            if (max <= percentages.length) {
                const levels = []
                for (let level = 1; level <= max; ++level)
                    levels.push({label: Math.round(level * 100 / max) + "%", level})
                return levels
            }
            return percentages.map(p => ({label: p + "%", level: light.clamp(p * max / 100)}))
        }
        property real remainder: 0
        function scroll(delta) {
            remainder += delta / 120
            const steps = Math.trunc(remainder)
            remainder -= steps
            if (steps) light.nudge(steps)
        }
        width: root.width
        visible: light.available
        enabled: !root.stateSource.readFailed
        spacing: 5
        Item {
            width: parent.width; height: 24
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                icon: row.light.keyboard ? "󰌌" : "󰃠"
                fallback: row.light.keyboard ? "K" : "D"
                family: root.tones.family
                tint: root.tones.ink
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 27; width: reading.x - x - 4
                color: root.tones.ink
                font.family: root.tones.family
                font.pixelSize: 14
                elide: Text.ElideRight
                text: row.title
            }
            Text {
                id: reading
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                color: root.tones.accent
                font.family: root.tones.family
                font.pixelSize: 14
                font.bold: true
                text: root.stateSource.readFailed ? "Unavailable" : row.light.failed ? "Set failed" : row.light.percent + "%"
            }
        }
        SliderTrack {
            visible: !row.stepped
            width: parent.width
            tones: root.tones
            label: row.title
            filled: true
            fraction: row.light.available ? row.light.value / row.light.maximum : 0
            onSeek: ratio => row.light.setLevel(ratio * row.light.maximum)
            onScroll: delta => row.scroll(delta)
            onNudge: steps => row.light.nudge(steps)
        }
        Row {
            visible: row.presets.length > 0
            width: parent.width
            spacing: 5
            Repeater {
                model: row.presets
                delegate: PanelButton {
                    required property var modelData
                    width: (row.width - 5 * (row.presets.length - 1)) / row.presets.length
                    label: modelData.label
                    tones: root.tones
                    primary: modelData.level === row.light.value
                    color: primary ? root.tones.accent : activeFocus || hovered ? root.tones.line : Qt.alpha(root.tones.ink, 0.06)
                    Accessible.name: row.title + " " + label
                    onActivated: row.light.setLevel(modelData.level)
                }
            }
        }
    }

    Channel { light: root.stateSource.display }
    Rectangle {
        visible: root.stateSource.display.available && root.stateSource.keyboard.available
        width: root.width; height: 1
        color: root.tones.line
    }
    Channel { light: root.stateSource.keyboard }
}

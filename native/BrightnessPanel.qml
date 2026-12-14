pragma ComponentBehavior: Bound
import QtQuick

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
        readonly property var labels: {
            if (!stepped) return ["10%", "25%", "50%", "75%", "100%"]
            if (light.maximum === 1) return ["Off", "On"]
            if (light.maximum === 2) return ["Off", "Low", "High"]
            if (light.maximum === 3) return ["Off", "Low", "Mid", "High"]
            return ["Off", "1", "2", "3", "4"]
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
            visible: row.stepped || !row.light.keyboard
            width: parent.width
            spacing: 5
            Repeater {
                model: row.labels
                delegate: PanelButton {
                    required property int index
                    required property string modelData
                    readonly property int targetLevel: row.stepped ? index
                        : row.light.clamp(parseInt(label, 10) * row.light.maximum / 100)
                    width: (row.width - 5 * (row.labels.length - 1)) / row.labels.length
                    label: modelData
                    tones: root.tones
                    primary: targetLevel === row.light.value
                    color: primary ? root.tones.accent : activeFocus || hovered ? root.tones.line : Qt.alpha(root.tones.ink, 0.06)
                    Accessible.name: row.title + " " + label
                    onActivated: row.light.setLevel(targetLevel)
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

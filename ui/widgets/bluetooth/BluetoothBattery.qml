pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Row {
    id: root
    required property var tones
    required property var level
    readonly property color tint: level !== null && level < 20 ? Style.config.theme.palette.red : tones.accent
    spacing: 5
    visible: level !== null
    Glyph {
        anchors.verticalCenter: parent.verticalCenter
        family: root.tones.family
        size: 15
        icon: ["󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"][Math.round(root.level / 10)]
        fallback: "Bat"
        tint: root.tint
    }
    Text {
        text: root.level + "%"
        color: root.tint
        font.family: root.tones.family
        font.pixelSize: 12
    }
}

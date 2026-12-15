import QtQuick

Rectangle {
    required property var tones
    anchors.fill: parent
    visible: enabled && parent.activeFocus
    color: "transparent"
    radius: 9
    border.width: tones.focusWidth
    border.color: tones.accent
}

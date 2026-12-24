import QtQuick
import ".."

Rectangle {
    required property var tones
    anchors.fill: parent
    property bool focused: parent.activeFocus
    visible: enabled && focused && FocusMode.keyboard
    color: "transparent"
    radius: 9
    border.width: tones.focusWidth
    border.color: tones.accent
}

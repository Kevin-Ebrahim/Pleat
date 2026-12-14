import QtQuick
import ".."

MouseArea {
    id: button
    required property string title
    required property var tones
    property real fold: 1
    signal dismissed()

    width: 36; height: width
    x: parent.width - width - 12 * fold
    y: 12 * fold
    hoverEnabled: true
    activeFocusOnTab: true
    Keys.onSpacePressed: dismissed()
    Keys.onReturnPressed: dismissed()
    Keys.onEnterPressed: dismissed()
    cursorShape: Qt.PointingHandCursor
    onClicked: dismissed()
    Accessible.role: Accessible.Button
    Accessible.name: "Close " + title
    Accessible.onPressAction: dismissed()
    FocusRing {
        tones: button.tones
        radius: width / 2
    }
    Glyph {
        anchors.centerIn: parent
        icon: "󰅖"
        fallback: "×"
        family: button.tones.family
        tint: button.containsMouse ? button.tones.accent : button.tones.muted
    }
}

import QtQuick
import ".."

MouseArea {
    id: button
    required property string title
    required property var tones
    property real fold: 1
    signal dismissed(bool immediate)

    width: 36; height: width
    x: parent.width - width - 12 * fold
    y: 12 * fold
    hoverEnabled: true
    activeFocusOnTab: true
    Keys.onSpacePressed: dismissed(true)
    Keys.onReturnPressed: dismissed(true)
    Keys.onEnterPressed: dismissed(true)
    cursorShape: Qt.PointingHandCursor
    onClicked: dismissed(false)
    Accessible.role: Accessible.Button
    Accessible.name: "Close " + title
    Accessible.onPressAction: dismissed(true)
    FocusRing {
        tones: button.tones
        radius: width / 2
    }
    PressFace {
        anchors.fill: parent
        down: button.pressed && button.containsMouse
        motionEnabled: button.tones.motionEnabled
        Glyph {
            anchors.centerIn: parent
            icon: "󰅖"
            fallback: "×"
            family: button.tones.family
            tint: tintFade.value
            ColorFade {
                id: tintFade
                motionEnabled: button.tones.motionEnabled && !button.activeFocus
                target: button.containsMouse ? button.tones.accent : button.tones.muted
            }
        }
    }
}

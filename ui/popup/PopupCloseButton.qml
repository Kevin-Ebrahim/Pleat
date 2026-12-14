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
    Glyph {
        anchors.centerIn: parent
        readonly property bool down: button.enabled && button.pressed && button.containsMouse
        scale: down && !Style.reduced ? 0.96 : 1
        opacity: down && Style.reduced ? 0.75 : 1
        Behavior on scale {
            enabled: !Style.reduced && button.tones.motionEnabled !== false
            NumberAnimation {
                duration: Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        Behavior on opacity {
            enabled: Style.reduced && button.tones.motionEnabled !== false
            NumberAnimation {
                duration: Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        icon: "󰅖"
        fallback: "×"
        family: button.tones.family
        tint: button.containsMouse ? button.tones.accent : button.tones.muted
    }
}

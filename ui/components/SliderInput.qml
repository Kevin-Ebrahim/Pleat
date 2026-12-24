import QtQuick
import ".."

MouseArea {
    id: track
    required property var tones
    required property string label
    property real focusMargin: 0
    property bool fineControl: false
    property bool fine: false
    signal scroll(int delta)
    signal nudge(int steps)

    activeFocusOnTab: enabled
    hoverEnabled: true
    preventStealing: true
    cursorShape: Qt.PointingHandCursor
    FocusRing {
        tones: track.tones
        enabled: !track.pressed
        anchors.topMargin: -track.focusMargin
        anchors.bottomMargin: -track.focusMargin
        radius: 10
        color: Qt.alpha(track.tones.accent, 0.05)
    }

    onPressed: forceActiveFocus()
    onWheel: wheel => {
        if (!wheel.angleDelta.y) return
        FocusMode.keyboard = false
        fine = fineControl && !!(wheel.modifiers & Qt.ShiftModifier)
        scroll(wheel.angleDelta.y)
        fine = false
    }
    Keys.onRightPressed: event => step(1, event.modifiers)
    Keys.onLeftPressed: event => step(-1, event.modifiers)
    function step(direction, modifiers) {
        FocusMode.keyboard = true
        fine = fineControl && !!(modifiers & Qt.ShiftModifier)
        nudge(direction)
        fine = false
    }
    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.onIncreaseAction: step(1, 0)
    Accessible.onDecreaseAction: step(-1, 0)
}

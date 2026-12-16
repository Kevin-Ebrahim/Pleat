import QtQuick
import ".."

MouseArea {
    id: track
    required property var tones
    required property string label
    property real focusMargin: 0
    property bool fineControl: false
    property bool fine: false
    property bool pointerFocus: false
    signal scroll(int delta)
    signal nudge(int steps)

    activeFocusOnTab: enabled
    hoverEnabled: true
    preventStealing: true
    cursorShape: Qt.PointingHandCursor
    FocusRing {
        tones: track.tones
        enabled: !track.pressed && !track.pointerFocus
        anchors.topMargin: -track.focusMargin
        anchors.bottomMargin: -track.focusMargin
        radius: 10
        color: Qt.alpha(track.tones.accent, 0.05)
    }

    // Retain arrow-key control after a drag without showing keyboard focus.
    onActiveFocusChanged: if (!activeFocus) pointerFocus = false
    onPressed: {
        pointerFocus = true
        forceActiveFocus()
    }
    onWheel: wheel => {
        if (!wheel.angleDelta.y) return
        pointerFocus = activeFocus
        fine = fineControl && !!(wheel.modifiers & Qt.ShiftModifier)
        scroll(wheel.angleDelta.y)
        fine = false
    }
    Keys.onRightPressed: event => step(1, event.modifiers)
    Keys.onLeftPressed: event => step(-1, event.modifiers)
    function step(direction, modifiers) {
        pointerFocus = false
        fine = fineControl && !!(modifiers & Qt.ShiftModifier)
        nudge(direction)
        fine = false
    }
    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.onIncreaseAction: step(1, 0)
    Accessible.onDecreaseAction: step(-1, 0)
}

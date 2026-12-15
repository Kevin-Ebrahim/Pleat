import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    required property bool checked
    required property bool pressed
    property bool animate: true
    width: 42; height: 24; radius: 12
    color: checked ? tones.accent : tones.muted
    opacity: enabled ? 1 : 0.45
    scale: pressed && tones.motionEnabled && !Style.reduced ? 0.97 : 1
    Behavior on scale {
        enabled: root.tones.motionEnabled && !Style.reduced
        NumberAnimation { duration: root.pressed ? Style.pressMs : Style.feedbackMs; easing.type: Easing.OutCubic }
    }
    Behavior on color {
        enabled: root.animate && root.tones.motionEnabled
        ColorAnimation { duration: 130; easing.type: Easing.OutCubic }
    }
    Rectangle {
        x: root.checked ? 21 : 3
        y: 3; width: 18; height: 18; radius: 9
        color: root.tones.paper
        Behavior on x {
            enabled: root.animate && root.tones.motionEnabled && !Style.reduced
            NumberAnimation {
                duration: 165
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
            }
        }
    }
}

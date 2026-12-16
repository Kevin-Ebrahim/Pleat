import QtQuick
import ".."

// Keep input and focus on the unscaled parent.
Rectangle {
    id: face
    required property bool down
    property bool motionEnabled: true
    color: "transparent"
    readonly property real pressedScale: width <= height ? 0.97 : 0.99
    scale: down && motionEnabled && !Style.reduced ? pressedScale : 1
    Behavior on scale {
        enabled: face.motionEnabled && !Style.reduced
        NumberAnimation {
            duration: face.down ? Style.buttonMs : Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
}

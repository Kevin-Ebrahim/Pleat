import QtQuick
import ".."

// Keep input and focus on the unscaled parent.
Rectangle {
    id: face
    required property bool down
    property bool motionEnabled: true
    color: "transparent"
    scale: down && motionEnabled && !Style.reduced ? 0.99 : 1
    Behavior on scale {
        enabled: face.motionEnabled && !Style.reduced
        NumberAnimation {
            duration: Style.buttonMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.buttonEase
        }
    }
}

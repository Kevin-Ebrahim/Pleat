import QtQuick
import ".."

// Keep input and focus on the unscaled parent.
Rectangle {
    id: face
    required property bool down
    property bool motionEnabled: true
    color: "transparent"
    property bool compact: width <= height
    readonly property real pressedScale: compact ? 0.96 : 0.985
    property real baseOpacity: 1
    readonly property bool canScale: motionEnabled && !Style.reduced
    opacity: baseOpacity * (down && !canScale ? 0.7 : 1)
    scale: down && canScale ? pressedScale : 1
    Behavior on scale {
        enabled: face.canScale
        NumberAnimation {
            duration: face.down ? Style.buttonMs : Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.buttonEase
        }
    }
}

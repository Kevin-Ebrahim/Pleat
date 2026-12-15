pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import ".."

Shape {
    id: root
    required property var tones
    property bool active: true
    property bool animated: tones.motionEnabled
    property real size: 14
    implicitWidth: size
    implicitHeight: size
    readonly property real diameter: Math.min(width, height)
    preferredRendererType: Shape.CurveRenderer
    visible: opacity > 0
    opacity: active ? 1 : 0
    scale: Style.reduced ? 1 : 0.9 + 0.1 * opacity
    Behavior on opacity {
        enabled: root.animated
        NumberAnimation {
            duration: Style.reduced ? Style.feedbackMs : Style.confirmationMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }

    component Ring: ShapePath {
        id: ring
        required property real sweep
        strokeWidth: root.diameter / 8
        capStyle: ShapePath.RoundCap
        fillColor: "transparent"
        PathAngleArc {
            centerX: root.width / 2
            centerY: root.height / 2
            radiusX: (root.diameter - ring.strokeWidth) / 2
            radiusY: radiusX
            startAngle: -90
            sweepAngle: ring.sweep
        }
    }
    Ring { sweep: 360; strokeColor: Qt.alpha(root.tones.accent, 0.22) }
    Ring { sweep: 120; strokeColor: root.tones.accent }

    NumberAnimation on rotation {
        running: root.visible && root.animated && !Style.reduced
        from: 0; to: 360
        duration: 800
        loops: Animation.Infinite
        easing.type: Easing.Linear
    }
}

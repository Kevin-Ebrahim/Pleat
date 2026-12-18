import QtQuick
import ".."

QtObject {
    id: root
    required property color target
    required property bool motionEnabled
    property int duration: Style.reduced ? Style.feedbackMs : Style.hoverMs
    property int easingType: Easing.BezierSpline
    property var curve: Style.hoverEase

    // Fade the contribution to the rendered pixel. Fading RGB and alpha
    // separately can flash when a dark fill changes to a light tint.
    property color premultiplied: Qt.rgba(target.r * target.a, target.g * target.a, target.b * target.a, target.a)
    Behavior on premultiplied {
        enabled: root.motionEnabled
        ColorAnimation {
            duration: root.duration
            easing.bezierCurve: root.curve
            easing.type: root.easingType
        }
    }

    // Use an existing animation's progress when colour must follow its position.
    function blendFrom(start, progress) {
        const a = start.a * (1 - progress)
        const b = value.a * progress
        const alpha = a + b
        if (!alpha) return "transparent"
        return Qt.rgba((start.r * a + value.r * b) / alpha, (start.g * a + value.g * b) / alpha,
                       (start.b * a + value.b * b) / alpha, alpha)
    }

    readonly property color value: {
        if (!motionEnabled) return target
        const c = premultiplied
        return c.a ? Qt.rgba(c.r / c.a, c.g / c.a, c.b / c.a, c.a) : "transparent"
    }
}

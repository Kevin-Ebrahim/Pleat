import QtQuick
import ".."

Behavior {
    onTargetValueChanged: {
        const closing = targetValue < targetProperty.object[targetProperty.name]
        resize.duration = closing ? 220 : Style.expandMs
        resize.easing.bezierCurve = closing ? [0.65, 0, 0.35, 1, 1, 1] : Style.feedbackEase
    }
    NumberAnimation {
        id: resize
        easing.type: Easing.BezierSpline
    }
}

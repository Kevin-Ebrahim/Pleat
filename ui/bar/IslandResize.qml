import QtQuick
import ".."

Behavior {
    onTargetValueChanged: {
        const closing = targetValue < targetProperty.object[targetProperty.name]
        resize.duration = closing ? Style.islandCloseMs : Style.expandMs
        resize.easing.bezierCurve = closing ? Style.layoutEase : Style.feedbackEase
    }
    NumberAnimation {
        id: resize
        easing.type: Easing.BezierSpline
    }
}

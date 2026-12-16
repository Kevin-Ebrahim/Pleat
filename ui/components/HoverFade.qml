import QtQuick
import ".."

// Each target fades independently, even when the pointer reverses mid-fade.
Behavior {
    PropertyAnimation {
        duration: Style.reduced ? Style.feedbackMs : 150
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
    }
}

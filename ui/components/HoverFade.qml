import QtQuick
import ".."

// Each target fades independently, even when the pointer reverses mid-fade.
Behavior {
    PropertyAnimation {
        duration: Style.reduced ? Style.feedbackMs : Style.hoverMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.hoverEase
    }
}

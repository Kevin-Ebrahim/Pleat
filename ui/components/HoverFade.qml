import QtQuick
import ".."

// Each target fades independently, even when the pointer reverses mid-fade.
Behavior {
    id: root
    property int duration: Style.hoverMs
    PropertyAnimation {
        duration: Style.reduced ? Style.feedbackMs : root.duration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.hoverEase
    }
}

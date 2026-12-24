import QtQuick
import ".."

ControlSlide {
    readonly property bool closing: to < value
    duration: closing ? Style.islandCloseMs : Style.expandMs
    easing.bezierCurve: closing ? Style.layoutEase : Style.feedbackEase
}

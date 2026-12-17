import QtQuick
import Quickshell.Widgets

Rectangle {
    id: track
    required property real value
    readonly property real fraction: Math.max(0, Math.min(1, value))
    required property color fillColor
    radius: height / 2

    ClippingRectangle {
        id: mask
        anchors.fill: parent
        radius: track.radius
        color: "transparent"
        visible: GraphicsInfo.api !== GraphicsInfo.Software
    }
    Rectangle {
        // Slide a full capsule behind the rounded mask. The software
        // backend has no shader masks, so draw the visible portion there.
        parent: mask.visible ? mask.contentItem : track
        width: mask.visible ? track.width : track.width * track.fraction
        height: track.height
        radius: track.radius
        transform: Translate { x: mask.visible ? track.width * (track.fraction - 1) : 0 }
        color: track.fillColor
    }
}

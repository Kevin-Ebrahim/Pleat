import QtQuick
import ".."

Rectangle {
    id: root
    property var skin: ({})
    property color baseColor: Style.paper
    property real baseRadius: height / 2
    property bool painted: true
    readonly property var fill: painted ? skin.background ?? baseColor : "transparent"
    readonly property color topFill: Array.isArray(fill) ? fill[0] : fill
    readonly property color bottomFill: Array.isArray(fill) ? fill[1] : fill
    property color bottomColor: bottomFill

    radius: Math.min(width / 2, height / 2, skin.radius ?? baseRadius)
    border.width: painted ? skin.border_width ?? 0 : 0
    border.color: skin.border_color ?? Style.line
    color: topFill
    gradient: bottomColor === color ? null : ramp
    property Gradient ramp: Gradient {
        GradientStop { position: 0; color: root.color }
        GradientStop { position: 1; color: root.bottomColor }
    }
}

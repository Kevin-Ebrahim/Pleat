import QtQuick
import ".."

Rectangle {
    id: root
    property var skin: ({})
    property color baseColor: Style.paper
    property real baseRadius: height / 2
    property bool painted: true
    property int duration: 0
    readonly property var fill: painted ? skin.background ?? baseColor : "transparent"
    property color bottomColor: Array.isArray(fill) ? fill[1] : fill

    radius: Math.min(width / 2, height / 2, skin.radius ?? baseRadius)
    border.width: painted ? skin.border_width ?? 0 : 0
    border.color: skin.border_color ?? Style.line
    color: Array.isArray(fill) ? fill[0] : fill
    gradient: bottomColor === color ? null : ramp
    property Gradient ramp: Gradient {
        GradientStop { position: 0; color: root.color }
        GradientStop { position: 1; color: root.bottomColor }
    }
    Behavior on color {
        enabled: root.duration > 0 && !Style.reduced
        ColorAnimation { duration: root.duration; easing.type: Easing.OutCubic }
    }
    Behavior on bottomColor {
        enabled: root.duration > 0 && !Style.reduced
        ColorAnimation { duration: root.duration; easing.type: Easing.OutCubic }
    }
}

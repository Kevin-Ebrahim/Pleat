import QtQuick
import QtQuick.Effects

RectangularShadow {
    required property var options
    offset: Qt.vector2d(0, options.shadow_offset ?? 9)
    blur: options.shadow_blur ?? 24
    color: options.shadow_color ?? "#33000000"
}

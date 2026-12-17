import QtQuick
import ".."

QtObject {
    id: root
    required property color target
    required property bool motionEnabled

    // Fade the contribution to the rendered pixel. Fading RGB and alpha
    // separately can flash when a dark fill changes to a light tint.
    property color premultiplied: Qt.rgba(target.r * target.a, target.g * target.a, target.b * target.a, target.a)
    HoverFade on premultiplied { enabled: root.motionEnabled }

    readonly property color value: {
        const c = premultiplied
        return c.a ? Qt.rgba(c.r / c.a, c.g / c.a, c.b / c.a, c.a) : "transparent"
    }
}

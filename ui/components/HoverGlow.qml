pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import ".."

Loader {
    id: root
    required property Rectangle targetFace
    required property color base
    required property color paper
    required property bool hovered
    required property bool motionEnabled
    property real strength: hovered ? 1 : 0
    HoverFade on strength { enabled: root.motionEnabled; duration: Style.hoverGlowMs }
    readonly property color fill: Qt.tint(base, Qt.alpha(paper.hslLightness < 0.5 ? "white" : "black", 0.4 * strength))

    anchors.fill: targetFace
    scale: targetFace.scale
    active: strength > 0
    sourceComponent: RectangularShadow {
        radius: root.targetFace.radius
        blur: Style.hoverGlowBlur
        color: root.base
        opacity: 0.55 * root.strength
    }
}

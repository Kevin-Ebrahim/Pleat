pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: wave
    required property WidgetState media
    required property string artUrl
    readonly property bool moving: visible && !!media?.active && !Style.reduced && media.tones.motionEnabled
    readonly property bool wide: width > 32
    property real phase: 0
    HoverHandler { id: hover }
    readonly property color ink: inkFade.value
    MediaArtColor {
        id: artwork
        cover: wave.visible && wave.media?.active && !wave.media.spec.active_color && !wave.media.spec.popup?.accent
            ? wave.artUrl : ""
        sourceSize: Qt.size(width, height)
    }
    readonly property color playingColor: artwork.tint.a && media
        ? Style.readable(Qt.tint(media.tones.accent, Qt.alpha(artwork.tint, 0.6)), Style)
        : media?.tones.accent ?? Style.accent
    ColorFade {
        id: inkFade
        motionEnabled: wave.media?.tones.motionEnabled ?? false
        target: hover.hovered ? Style.ink : wave.media?.active ? wave.playingColor : Style.muted
    }
    NumberAnimation on phase {
        running: wave.moving
        from: 0; to: 2 * Math.PI
        duration: 800
        loops: Animation.Infinite
        easing.type: Easing.Linear
    }
    Repeater {
        id: bars
        model: wave.wide ? [4, 8, 14, 8, 6, 12, 16, 10, 6, 12, 8, 4] : [6, 14, 10, 16, 8]
        Rectangle {
            id: stem
            required property int index
            required property int modelData
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(index * (wave.width - width) / Math.max(1, bars.count - 1))
            width: 2
            height: modelData
            radius: 1
            color: wave.ink
            transform: Scale {
                origin.y: stem.height / 2
                yScale: wave.moving ? 1 + 0.2 * Math.sin(wave.phase + stem.index * 4 * Math.PI / 5)
                                    : wave.media?.active ? 1 : 0.5
            }
        }
    }
}

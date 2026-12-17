import QtQuick
import ".."

PanelButton {
    id: root
    required property string icon
    required property string fallback
    property int size: 18
    property bool pending: false
    width: 32; height: 32
    labelOpacity: 0
    Glyph {
        buttonIcon: true
        anchors.centerIn: parent
        family: root.tones.family
        icon: root.icon
        fallback: root.fallback
        tint: tintFade.value
        ColorFade {
            id: tintFade
            motionEnabled: root.tones.motionEnabled && !root.activeFocus
            target: root.hovered || root.activeFocus ? root.tones.ink : root.tones.muted
        }
        size: root.size
        opacity: 1 - spinner.opacity
    }
    Spinner {
        id: spinner
        anchors.centerIn: parent
        tones: root.tones
        active: root.pending
    }
}

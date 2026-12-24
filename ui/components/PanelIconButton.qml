import QtQuick
import ".."

PanelButton {
    id: root
    required property string icon
    required property string fallback
    property int size: 18
    property bool pending: false
    property bool accented: false
    property real iconRotation: 0
    width: Style.panelIconButtonSize; height: Style.panelIconButtonSize
    labelOpacity: 0
    Glyph {
        buttonIcon: true
        anchors.centerIn: parent
        family: root.tones.family
        icon: root.icon
        fallback: root.fallback
        rotation: selected ? root.iconRotation : 0
        tint: tintFade.value
        ColorFade {
            id: tintFade
            motionEnabled: root.tones.motionEnabled && !root.activeFocus
            target: root.accented ? root.tones.accent
                : root.hovered || root.activeFocus ? root.tones.ink : root.tones.muted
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

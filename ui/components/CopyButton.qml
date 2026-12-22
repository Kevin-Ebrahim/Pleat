import QtQuick
import Quickshell
import ".."

PanelButton {
    id: root
    required property string subject
    required property string value
    property bool iconOnly: true
    property bool revealIcon: false
    width: iconOnly ? 26 : 92
    height: iconOnly ? 30 : 34
    secondary: !iconOnly
    label: feedback.running ? "Copied" : "Copy " + subject
    labelOpacity: iconOnly ? 0 : 1
    labelColor: feedback.running ? tones.accent : tones.ink
    onValueChanged: feedback.stop()
    onVisibleChanged: if (!visible) feedback.stop()
    onEnabledChanged: if (!enabled) feedback.stop()
    onActivated: {
        if (!enabled || !value) return
        Quickshell.clipboardText = value
        feedback.restart()
    }
    Timer { id: feedback; interval: Style.copiedMs }
    Glyph {
        visible: root.iconOnly
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: root.revealIcon ? (parent.width - width) / 2 - 7 : 0
        opacity: root.revealIcon && !feedback.running ? root.highlight : 1
        buttonIcon: true
        family: root.tones.family
        size: 14
        icon: feedback.running ? "󰄬" : "󰆏"
        fallback: feedback.running ? "✓" : "⧉"
        tint: tintFade.value
        ColorFade {
            id: tintFade
            motionEnabled: root.tones.motionEnabled && !root.activeFocus && !feedback.running
            target: feedback.running ? root.tones.accent
                : root.hovered || root.activeFocus ? root.tones.ink : root.tones.muted
        }
    }
}

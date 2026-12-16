import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    property string icon: ""
    required property string label
    property string fallback: ""
    required property bool checked
    required property bool busy
    property int trailingSpace: 0
    signal toggled(bool byPointer)

    readonly property real switchX: x + mark.x
    x: -Style.toggleOutset
    width: parent.width + 2 * Style.toggleOutset
    height: 36
    radius: 9
    activeFocusOnTab: enabled
    color: activeFocus || toggle.containsMouse ? tones.line : Qt.alpha(tones.line, 0)
    border.width: toggle.enabled && activeFocus ? tones.focusWidth : 0
    border.color: tones.accent
    HoverFade on color { enabled: root.tones.motionEnabled && !root.activeFocus }
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checked: checked
    function activate(mouse = false) {
        if (!enabled || busy) return
        mark.animate = mouse
        toggled(mouse)
    }
    Accessible.onPressAction: activate()
    Keys.onSpacePressed: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    Glyph {
        id: glyph
        visible: !!root.icon || !!root.fallback
        x: Style.toggleOutset
        anchors.verticalCenter: parent.verticalCenter
        family: root.tones.family
        icon: root.icon
        fallback: root.fallback
        tint: root.checked ? root.tones.accent : root.tones.muted
    }
    Text {
        x: glyph.visible ? glyph.x + glyph.width + 9 : Style.toggleOutset
        width: Math.max(0, mark.x - x - 6 - root.trailingSpace)
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 11
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.tones.ink
        font.family: root.tones.family
        font.pixelSize: glyph.visible ? 15 : 13
    }
    SwitchMark {
        id: mark
        anchors.right: parent.right
        anchors.rightMargin: Style.switchInset
        anchors.verticalCenter: parent.verticalCenter
        checked: root.checked
        tones: root.tones
        pressed: toggle.pressed && !root.busy
    }
    MouseArea {
        id: toggle
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activate(true)
    }
}

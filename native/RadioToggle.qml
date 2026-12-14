import QtQuick

Rectangle {
    id: root
    required property var tones
    required property string icon
    required property string label
    required property string fallback
    required property bool checked
    required property bool busy
    signal toggled()

    height: 32
    radius: 9
    activeFocusOnTab: enabled
    color: activeFocus || toggle.containsMouse ? tones.line : "transparent"
    Behavior on color {
        enabled: !root.activeFocus
        ColorAnimation { duration: 90 }
    }
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checked: checked
    function activate(mouse = false) {
        if (!enabled || busy) return
        mark.animate = mouse
        toggled()
    }
    Accessible.onPressAction: activate()
    Keys.onSpacePressed: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    Glyph {
        x: 4
        anchors.verticalCenter: parent.verticalCenter
        family: root.tones.family
        icon: root.icon
        fallback: root.fallback
        tint: root.checked ? root.tones.accent : root.tones.muted
    }
    Text {
        x: 34
        width: mark.x - x - 6
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.tones.ink
        font.family: root.tones.family
        font.pixelSize: 15
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 12
    }
    SwitchMark {
        id: mark
        anchors.right: parent.right
        anchors.rightMargin: 4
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

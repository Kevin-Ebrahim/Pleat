import QtQuick

Rectangle {
    id: root
    required property var tones
    required property string label
    property bool primary: false
    property color backgroundColor: "transparent"
    property color labelColor: primary ? tones.paper : tones.ink
    property int fontSize: 12
    property real labelOpacity: 1
    property bool pointerActivation: false
    readonly property bool hovered: mouse.containsMouse
    readonly property bool pressed: mouse.pressed
    signal activated()

    implicitWidth: title.implicitWidth + 20
    implicitHeight: 29
    radius: 8
    color: primary ? tones.accent : mouse.containsMouse || activeFocus ? tones.line : backgroundColor
    border.width: enabled && activeFocus ? tones.focusWidth : 0
    border.color: primary ? tones.ink : tones.accent
    opacity: !enabled ? 0.45 : mouse.pressed ? 0.7 : 1
    activeFocusOnTab: enabled
    Accessible.name: label
    Accessible.role: Accessible.Button
    Accessible.onPressAction: if (enabled) activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    Text {
        id: title
        anchors.centerIn: parent
        text: root.label
        opacity: root.labelOpacity
        textFormat: Text.PlainText
        font.family: root.tones.family
        font.pixelSize: root.fontSize
        color: root.labelColor
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            root.pointerActivation = true
            try { root.activated() }
            finally { root.pointerActivation = false }
        }
    }
}

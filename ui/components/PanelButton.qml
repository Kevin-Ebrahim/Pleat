import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    required property string label
    property bool primary: false
    property color backgroundColor: "transparent"
    property color labelColor: primary ? tones.paper : tones.ink
    property int fontSize: 12
    property real labelOpacity: 1
    property real hitMargin: 0
    property bool pointerActivation: false
    readonly property bool hovered: enabled && hover.hovered
    readonly property bool pressed: mouse.pressed && mouse.containsMouse
    property real contentScale: pressed && tones.motionEnabled && !Style.reduced ? 0.97 : 1
    Behavior on contentScale {
        enabled: root.tones.motionEnabled && !Style.reduced
        NumberAnimation {
            duration: root.pressed ? Style.pressMs : Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    signal activated()

    implicitWidth: title.implicitWidth + 20
    implicitHeight: 29
    radius: 8
    color: primary ? (hovered ? Qt.tint(tones.accent, Qt.alpha(tones.ink, 0.12)) : tones.accent)
        : hovered || activeFocus ? tones.line : backgroundColor
    border.width: enabled && activeFocus ? tones.focusWidth : 0
    border.color: primary ? tones.ink : tones.accent
    opacity: !enabled ? 0.45 : pressed ? 0.78 : 1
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
        width: Math.min(implicitWidth, Math.max(0, parent.width - 6))
        horizontalAlignment: Text.AlignHCenter
        maximumLineCount: 1
        elide: Text.ElideRight
        scale: root.contentScale
        text: root.label
        opacity: root.labelOpacity
        textFormat: Text.PlainText
        font.family: root.tones.family
        font.pixelSize: root.fontSize
        color: root.labelColor
    }
    HoverHandler {
        id: hover
        margin: root.hitMargin
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        cursorShape: Qt.PointingHandCursor
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.margins: -root.hitMargin
        onClicked: {
            root.pointerActivation = true
            try { root.activated() }
            finally { root.pointerActivation = false }
        }
    }
}

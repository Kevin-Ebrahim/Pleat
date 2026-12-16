import QtQuick
import ".."

Item {
    id: root
    required property var tones
    required property string label
    property bool primary: false
    property bool secondary: false
    property color backgroundColor: "transparent"
    property color labelColor: primary ? tones.paper : tones.ink
    property int fontSize: 12
    property real labelOpacity: 1
    property real hitMargin: 0
    property bool pointerActivation: false
    readonly property bool hovered: enabled && hover.hovered
    readonly property bool pressed: mouse.pressed && mouse.containsMouse
    default property alias content: face.data
    property alias radius: face.radius
    property color focusColor: primary ? tones.ink : tones.accent
    property color color: primary ? (hovered ? Qt.tint(tones.accent, Qt.alpha(tones.ink, 0.12)) : tones.accent)
        : secondary ? Qt.alpha(tones.ink, hovered || activeFocus ? 0.08 : 0.05)
        : hovered || activeFocus ? tones.line : backgroundColor
    signal activated()

    implicitWidth: title.implicitWidth + 20
    implicitHeight: 29
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: enabled
    Accessible.name: label
    Accessible.role: Accessible.Button
    Accessible.onPressAction: if (enabled) activated()
    Keys.onReturnPressed: activated()
    Keys.onEnterPressed: activated()
    Keys.onSpacePressed: activated()

    PressFace {
        id: face
        anchors.fill: parent
        down: root.pressed
        motionEnabled: root.tones.motionEnabled
        radius: 8
        color: root.color
        Behavior on color {
            enabled: root.tones.motionEnabled && !root.activeFocus
            ColorAnimation {
                duration: Style.buttonMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.buttonEase
            }
        }
        Text {
            id: title
            anchors.centerIn: parent
            width: Math.min(implicitWidth, Math.max(0, parent.width - 6))
            horizontalAlignment: Text.AlignHCenter
            maximumLineCount: 1
            elide: Text.ElideRight
            text: root.label
            opacity: root.labelOpacity
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.pixelSize: root.fontSize
            color: root.labelColor
        }
    }
    FocusRing {
        tones: root.tones
        radius: root.radius
        border.color: root.focusColor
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

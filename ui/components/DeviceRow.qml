import QtQuick
import ".."

Rectangle {
    id: root
    required property var entry
    required property var tones
    required property string icon
    required property string fallback
    required property string label
    required property string status
    required property bool highlighted
    property int trailingSpace: 0
    property bool locked: false
    property bool connected: false
    property real contentOffset: 0
    property bool pointerActivation: false
    property bool hoverEnabled: true
    readonly property bool hovered: hoverEnabled && hover.hovered && !activeFocus
    signal pressed()
    signal activated()

    width: ListView.view.width; height: 38
    radius: 9
    color: activeFocus ? tones.line
        : connected ? Qt.alpha(tones.accent, 0.12) : "transparent"
    border.width: enabled && activeFocus ? tones.focusWidth : 0
    border.color: tones.accent
    Accessible.name: label
    Accessible.description: status
    Accessible.role: Accessible.Button
    Accessible.onPressAction: if (enabled) activated()
    HoverHandler {
        id: hover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        cursorShape: Qt.PointingHandCursor
    }
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        color: root.tones.line
        opacity: root.hovered ? 1 : 0
        Behavior on opacity {
            enabled: root.tones.motionEnabled && root.hoverEnabled && !root.activeFocus
            NumberAnimation {
                duration: Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
    }
    Item {
        anchors.fill: parent
        transform: Translate { x: root.contentOffset }
        opacity: visible && enabled && mouse.pressed && mouse.containsMouse ? 0.75 : 1
        Behavior on opacity {
            enabled: root.tones.motionEnabled !== false && root.visible
            NumberAnimation {
                duration: Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        Glyph {
            x: 9
            anchors.verticalCenter: parent.verticalCenter
            icon: root.icon
            family: root.tones.family
            fallback: root.fallback
            tint: root.connected ? root.tones.accent : root.tones.muted
            size: 16
        }
        Text {
            id: name
            x: 36
            width: Math.max(0, (root.trailingSpace ? parent.width - root.trailingSpace : tag.x) - x - 8)
            anchors.verticalCenter: parent.verticalCenter
            text: root.label
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: /[@_]|[0-9]$/.test(text) ? Text.ElideMiddle : Text.ElideRight
            font.family: root.tones.family
            font.pixelSize: 14
            color: root.tones.ink
        }
        Text {
            id: tag
            visible: !root.trailingSpace
            anchors.right: parent.right
            anchors.rightMargin: 9
            anchors.verticalCenter: parent.verticalCenter
            text: root.locked ? "" : root.status
            width: root.locked ? 14 : implicitWidth
            textFormat: Text.PlainText
            color: root.highlighted ? root.tones.accent : root.tones.muted
            font.family: root.tones.family
            font.pixelSize: 12
        }
        Glyph {
            anchors.centerIn: tag
            visible: root.locked
            icon: "󰌾"
            fallback: "*"
            size: 14
            tint: root.tones.muted
            family: root.tones.family
        }
    }
    PanelHint {
        tones: root.tones
        label: root.label
        requested: name.truncated && root.hovered && !mouse.pressed
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        onPressed: root.pressed()
        onClicked: {
            root.pointerActivation = true
            try { root.activated() }
            finally { root.pointerActivation = false }
        }
    }
}

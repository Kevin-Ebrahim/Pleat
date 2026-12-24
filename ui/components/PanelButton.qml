import QtQuick
import ".."

Item {
    id: root
    required property var tones
    required property string label
    property string actionId: ""
    property bool primary: false
    property bool glowEnabled: primary
    property bool secondary: false
    property color backgroundColor: secondary ? Qt.alpha(tones.ink, 0.05) : "transparent"
    property color labelColor: primary ? tones.paper : tones.ink
    property int fontSize: 12
    property real labelOpacity: 1
    property real hitMargin: 0
    property bool hoverEnabled: true
    readonly property bool hovered: enabled && hoverEnabled && hover.hovered
    readonly property bool pressed: mouse.pressed && mouse.containsMouse
    default property alias content: face.data
    property alias radius: face.radius
    property color focusColor: primary ? tones.ink : tones.accent
    property real hoverProgress: hovered && !glowEnabled ? 1 : 0
    HoverFade on hoverProgress { enabled: root.tones.motionEnabled && root.hoverEnabled }
    readonly property real highlight: ring.visible ? 1 : hoverProgress
    readonly property color hoverColor: tones.line
    property color color: {
        if (glowEnabled) return glow.fill
        if (primary) return Qt.tint(tones.accent, Qt.alpha(tones.ink, 0.12 * hoverProgress))
        if (!backgroundColor.a) return Qt.alpha(hoverColor, hoverColor.a * highlight)
        if (backgroundColor.a === 1) return Qt.tint(backgroundColor, Qt.alpha(tones.ink, 0.12 * highlight))
        // Keep the tint fixed. Interpolating toward a different, opaque
        // colour can flash brighter than either endpoint.
        return Qt.alpha(backgroundColor, Math.min(1, backgroundColor.a * (1 + highlight)))
    }
    signal activated(bool byPointer)

    implicitWidth: title.implicitWidth + 20
    implicitHeight: 29
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: enabled
    Accessible.name: label
    Accessible.role: Accessible.Button
    Accessible.onPressAction: if (enabled) activated(false)
    Keys.onReturnPressed: activated(false)
    Keys.onEnterPressed: activated(false)
    Keys.onSpacePressed: activated(false)

    HoverGlow {
        id: glow
        targetFace: face
        base: root.tones.accent
        paper: root.tones.paper
        hovered: root.glowEnabled && root.hovered
        motionEnabled: root.tones.motionEnabled
    }
    PressFace {
        id: face
        anchors.fill: parent
        down: root.pressed
        motionEnabled: root.tones.motionEnabled
        radius: 8
        color: root.color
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
        id: ring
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
        property string pressedAction
        onPressed: pressedAction = root.actionId
        onClicked: if (pressedAction === root.actionId) root.activated(true)
    }
}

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
    property int actionWidth: 0
    property int trailingSpace: 0
    property string statusIcon: ""
    property bool connected: false
    property bool animateConnection: false
    property real contentOffset: 0
    required property var searchList
    readonly property bool hoverEnabled: searchList.hoverEnabled
    enabled: searchList.canChoose(entry)
    readonly property bool focused: activeFocus && FocusMode.keyboard
    readonly property bool hovered: hoverEnabled && mouse.containsMouse && !focused
    function activated(pointer = false) { if (enabled) searchList.choose(entry, pointer) }

    width: ListView.view.width; height: 38
    radius: 9
    color: connectionFade.value
    ColorFade {
        id: connectionFade
        motionEnabled: root.animateConnection && root.tones.motionEnabled && !root.focused
        target: root.focused ? root.tones.line
            : root.connected ? Qt.alpha(root.tones.accent, 0.12) : "transparent"
        duration: Style.feedbackMs
        easingType: Easing.Linear
    }
    border.width: enabled && focused ? tones.focusWidth : 0
    border.color: tones.accent
    Accessible.name: label
    Accessible.description: status
    Accessible.role: Accessible.Button
    Accessible.onPressAction: if (enabled) activated()
    Rectangle {
        anchors.fill: parent
        radius: root.radius
        readonly property bool down: mouse.pressed && mouse.containsMouse
        color: down ? Qt.tint(root.tones.line, Qt.alpha(root.tones.ink, 0.06)) : root.tones.line
        opacity: down || root.hovered ? 1 : 0
        HoverFade on opacity { enabled: root.tones.motionEnabled && root.hoverEnabled && !root.focused }
    }
    Item {
        anchors.fill: parent
        transform: Translate { x: root.contentOffset }
        Glyph {
            x: Style.rowInset
            anchors.verticalCenter: parent.verticalCenter
            icon: root.icon
            family: root.tones.family
            fallback: root.fallback
            tint: root.connected ? root.tones.accent : root.tones.muted
            size: 16
        }
        Text {
            id: name
            x: Style.rowLabelX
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
            anchors.rightMargin: Style.rowInset + root.actionWidth
            anchors.verticalCenter: parent.verticalCenter
            text: symbol.selected ? "" : root.status
            width: symbol.selected ? symbol.size : implicitWidth
            textFormat: Text.PlainText
            color: root.highlighted ? root.tones.accent : root.tones.muted
            font.family: root.tones.family
            font.pixelSize: 12
        }
        Glyph {
            id: symbol
            anchors.centerIn: tag
            visible: !!selected
            icon: root.statusIcon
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
        anchors.rightMargin: root.actionWidth
        anchors.topMargin: -(root.ListView.view?.spacing ?? 0) / 2
        anchors.bottomMargin: anchors.topMargin
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: root.searchList.stopScroll()
        onClicked: root.activated(true)
    }
}

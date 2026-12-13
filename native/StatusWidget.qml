pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property var spec
    required property bool popupOpen
    required property PopupPage page
    signal popupRequested()

    readonly property WidgetState provider: backend.item as WidgetState
    readonly property bool active: provider?.active ?? false
    readonly property bool failed: provider?.failed ?? false
    readonly property string displayedIcon: glyph.selected || glyph.fallback
    readonly property real iconCenter: label.text ? 3 + glyph.size / 2 : Style.diameter / 2
    readonly property bool interactive: Object.values(spec.interactions).some(value => value !== "none")
    visible: provider?.available ?? false
    height: Style.diameter
    width: label.text ? label.x + label.implicitWidth + 9 : Style.diameter
    opacity: spec.opacity ?? 1

    Loader {
        id: backend
        sourceComponent: {
            switch (root.spec.source) {
            case "audio": return audio
            case "network": return network
            case "battery": return battery
            default: return command
            }
        }
    }
    Component { id: audio; AudioState { spec: root.spec } }
    Component { id: network; NetworkState { spec: root.spec } }
    Component { id: battery; BatteryState { spec: root.spec } }
    Component { id: command; CommandState { spec: root.spec } }

    function click(gesture) {
        const binding = spec.interactions[gesture]
        if (binding === "popup") popupRequested()
        else if (binding === "action") provider.trigger()
    }

    Rectangle {
        anchors.centerIn: parent
        width: parent.width - 6; height: 30; radius: 15
        color: Style.line
        opacity: pointer.containsMouse && !root.popupOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 125; easing.type: Easing.OutCubic } }
    }
    Rectangle {
        anchors.centerIn: parent
        width: parent.width - 6; height: 30; radius: 15
        color: root.spec.active_color ?? Style.accent
        opacity: root.popupOpen ? 0.22 : 0
        Behavior on opacity { NumberAnimation { duration: 125; easing.type: Easing.OutCubic } }
    }
    Glyph {
        id: glyph
        x: root.iconCenter - width / 2
        anchors.verticalCenter: parent.verticalCenter
        choices: root.provider?.iconChoices ?? []
        fallback: root.provider?.fallback ?? ""
        size: root.spec.size ?? 18
        tint: root.popupOpen || (pointer.containsMouse && root.spec.popup)
              ? root.spec.active_color ?? Style.accent : root.provider?.tint ?? Style.ink
        opacity: root.failed ? 0.4 : pointer.pressed ? 0.7 : 1
    }
    Text {
        id: label
        anchors.verticalCenter: parent.verticalCenter
        x: Math.max(25, glyph.x + glyph.width + 4)
        font.family: Style.family
        font.pixelSize: 13
        text: root.provider?.suffix ?? ""
        color: root.spec.color ?? Style.ink
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: root.interactive
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onClicked: mouse => root.click(mouse.button === Qt.LeftButton ? "left"
            : mouse.button === Qt.RightButton ? "right" : "middle")
        onWheel: wheel => {
            if (root.spec.interactions.scroll === "adjust") root.provider.scroll(wheel.angleDelta.y)
        }
        Accessible.name: root.provider?.title ?? root.spec.id
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.click("left")
    }
}

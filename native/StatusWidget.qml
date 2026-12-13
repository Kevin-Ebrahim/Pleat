pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property var spec
    required property bool detached
    required property bool split
    signal popupRequested()

    readonly property WidgetState provider: backend.item as WidgetState
    readonly property bool active: provider?.active ?? false
    readonly property bool failed: provider?.failed ?? false
    readonly property real naturalWidth: label.text ? 34 + label.implicitWidth : Style.diameter
    readonly property real iconCenter: label.text ? 3 + (spec.size ?? 18) / 2 : naturalWidth / 2
    readonly property bool interactive: Object.values(spec.interactions).some(value => value !== "none")
    visible: provider?.available ?? false
    height: Style.diameter
    width: split ? 0 : naturalWidth
    opacity: spec.opacity ?? 1
    Behavior on width {
        enabled: root.detached && !Style.reduced
        NumberAnimation {
            duration: Math.round(205 * (root.spec.popup?.duration ?? 285) / 285)
            easing.type: Easing.InOutCubic
        }
    }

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
        visible: pointer.containsMouse && !root.detached
        color: Style.line
    }
    Glyph {
        visible: !root.detached
        x: root.iconCenter - width / 2
        anchors.verticalCenter: parent.verticalCenter
        icon: root.provider?.icon ?? ""
        fallback: root.provider?.fallback ?? ""
        size: root.spec.size ?? 18
        tint: pointer.containsMouse && root.spec.popup
              ? root.spec.active_color ?? Style.accent : root.provider?.tint ?? Style.ink
        opacity: root.failed ? 0.4 : pointer.pressed ? 0.7 : 1
    }
    Text {
        id: label
        visible: !root.detached
        anchors.verticalCenter: parent.verticalCenter
        x: 25
        font.family: Style.family
        font.pixelSize: 13
        text: root.provider?.suffix ?? ""
        color: root.spec.color ?? Style.ink
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: root.interactive && !root.detached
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

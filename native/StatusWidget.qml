pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Networking
import Quickshell.Services.UPower

Item {
    id: root
    required property var spec
    required property bool split
    readonly property bool isAudio: spec.source === "audio"
    readonly property bool isBattery: spec.source === "battery"
    readonly property var battery: isBattery ? UPower.displayDevice : null
    readonly property int percent: Math.round((battery?.percentage ?? 0) * 100)
    readonly property var device: spec.source === "network"
        ? Networking.devices.values.find(d => d.connected && (d.type === DeviceType.Wifi || d.type === DeviceType.Wired))
        : null
    readonly property CommandState stateProvider: command.item as CommandState
    readonly property bool active: spec.source === "network" ? !!device : stateProvider?.active ?? false
    readonly property bool failed: stateProvider?.failed ?? false

    opacity: spec.opacity ?? 1
    height: Style.diameter
    width: isAudio && split ? 0 : isBattery ? 34 + charge.implicitWidth : Style.diameter
    visible: !isBattery || !!battery?.isPresent
    Behavior on width {
        enabled: root.isAudio && !Style.reduced
        NumberAnimation { duration: 205; easing.type: Easing.InOutCubic }
    }

    Loader {
        id: command
        active: root.spec.source === "command"
        sourceComponent: CommandState { spec: root.spec }
    }

    function systemIcon() {
        if (isBattery) {
            if (battery?.state === UPowerDeviceState.Charging) return "󰂄"
            const levels = ["󰁺","󰁻","󰁼","󰁽","󰁾","󰁿","󰂀","󰂁","󰂂","󰁹"]
            return levels[Math.min(9, Math.floor(percent / 10))]
        }
        if (spec.source === "network") {
            if (!device) return "󰤮"
            if (device.type === DeviceType.Wired) return "󰈀"
            const network = device.networks.values.find(n => n.connected)
            const strength = (network?.signalStrength ?? 0) * 100
            return strength >= 60 ? "󰤨" : strength >= 50 ? "󰤥" : strength >= 40 ? "󰤢" : "󰤟"
        }
        return ""
    }

    Rectangle {
        anchors.centerIn: parent
        width: 30; height: 30; radius: 15
        color: pointer.containsMouse ? Style.line : "transparent"
    }
    Glyph {
        visible: !root.isAudio
        x: root.isBattery ? 3 : (root.width - width) / 2
        anchors.verticalCenter: parent.verticalCenter
        icon: root.spec.icon ?? root.systemIcon()
        fallback: root.spec.fallback ?? "?"
        size: root.spec.size ?? 18
        tint: root.active && (command.item || root.spec.active_color) ? root.spec.active_color ?? Style.accent : root.spec.color ?? Style.ink
        opacity: root.failed ? 0.4 : pointer.pressed ? 0.7 : 1
    }
    Text {
        id: charge
        visible: root.isBattery
        anchors.verticalCenter: parent.verticalCenter
        x: 25
        font.family: Style.family
        font.pixelSize: 13
        text: root.percent + "%"
        color: root.spec.color ?? Style.ink
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: !!command.item
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.stateProvider.trigger()
        Accessible.name: root.spec.label ?? root.spec.id
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.stateProvider.trigger()
    }
}

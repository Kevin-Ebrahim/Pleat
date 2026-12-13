import QtQuick
import Quickshell.Networking

WidgetState {
    readonly property var device: Networking.devices.values.find(d =>
        d.connected && (d.type === DeviceType.Wifi || d.type === DeviceType.Wired))
    active: !!device
    highlighted: active && !!spec.active_color
    data: ({connected: active})
    symbol: {
        if (!device) return "󰤮"
        if (device.type === DeviceType.Wired) return "󰈀"
        const network = device.networks.values.find(n => n.connected)
        const strength = (network?.signalStrength ?? 0) * 100
        return strength >= 60 ? "󰤨" : strength >= 50 ? "󰤥" : strength >= 40 ? "󰤢" : "󰤟"
    }
}

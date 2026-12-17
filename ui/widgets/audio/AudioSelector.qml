import QtQuick
import "../.."

PanelSelector {
    required property AudioDevice channel
    model: channel.devices
    selectedIndex: channel.devices.indexOf(channel.node)
    pending: !!channel.requestedDevice
    displayText: channel.title(channel.requestedDevice ?? channel.node)
    enabled: !pending && (count > 1 || (count > 0 && !channel.node))
    onActivated: index => channel.select(channel.devices[index])
    menuWidth: Math.max(190, width + 47)
    menuOffset: 10
    describe: device => ({
        label: channel.title(device),
        icon: !channel.output ? "󰍬" : channel.headphones(device) ? "󰋋" : "",
        fallback: channel.output ? "Vol" : "Mic"
    })
}

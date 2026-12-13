import QtQuick
import Quickshell.Services.UPower

WidgetState {
    readonly property var battery: UPower.displayDevice
    readonly property int percent: Math.round((battery?.percentage ?? 0) * 100)
    available: !!battery?.isPresent
    suffix: percent + "%"
    data: ({percent})
    symbol: {
        if (battery?.state === UPowerDeviceState.Charging) return "󰂄"
        const levels = ["󰁺","󰁻","󰁼","󰁽","󰁾","󰁿","󰂀","󰂁","󰂂","󰁹"]
        return levels[Math.min(9, Math.floor(percent / 10))]
    }
}

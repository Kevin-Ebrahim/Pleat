pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.UPower
import "../.."

WidgetState {
    id: root
    labelSample: "100%"
    property var battery: UPower.displayDevice
    property var packs: UPower.devices.values.filter(d => d.isLaptopBattery && d.isPresent)
    property bool unplugged: UPower.onBattery
    readonly property int percent: Math.max(0, Math.min(100, Math.round((battery?.percentage ?? 0) * 100)))
    readonly property bool charging: battery?.state === UPowerDeviceState.Charging
    readonly property bool discharging: battery?.state === UPowerDeviceState.Discharging
    readonly property bool critical: discharging && percent <= Style.batteryCriticalPercent
    readonly property bool low: discharging && percent <= Style.batteryLowPercent
    statusColor: critical ? Style.palette.battery_critical
                         : low ? Style.palette.battery_low : null
    readonly property string status: {
        switch (battery?.state) {
        case UPowerDeviceState.Charging: return "Charging"
        case UPowerDeviceState.Discharging: return "Discharging"
        case UPowerDeviceState.FullyCharged: return "Fully charged"
        case UPowerDeviceState.PendingCharge: return "Charging paused"
        case UPowerDeviceState.PendingDischarge: return "Idle"
        case UPowerDeviceState.Empty: return "Empty"
        default: return "Unknown"
        }
    }
    readonly property real watts: Math.abs(battery?.changeRate ?? 0)
    readonly property real energy: battery?.energy ?? 0
    readonly property real capacity: battery?.energyCapacity ?? 0
    // The display device often omits health. A single physical pack's
    // health is meaningful here, but not one arbitrary pack out of several.
    readonly property var health: {
        const pack = battery?.healthSupported ? battery : packs.length === 1 ? packs[0] : null
        return pack?.healthSupported && pack.healthPercentage > 0 ? Math.round(pack.healthPercentage) : null
    }
    readonly property int seconds: {
        if (!charging && !discharging) return 0
        const reported = charging ? battery.timeToFull : battery.timeToEmpty
        if (reported > 0 && Number.isFinite(reported)) return Math.round(reported)
        // At very low rates the display rounds to 0.0 W. Wait for a useful sample.
        if (!(watts >= 0.1 && capacity > 0 && energy >= 0 && energy <= capacity)) return 0
        return Math.round(3600 * (charging ? capacity - energy : energy) / watts)
    }

    readonly property PowerProfileState power: PowerProfileState {
        setCommand: root.spec.profile_command
        available: root.available
    }
    onRefresh: power.refresh()
    available: !!battery?.isPresent && !!battery?.isLaptopBattery
    active: charging
    highlighted: charging && !!spec.active_color
    iconColor: charging ? Style.accent : null
    suffix: percent + "%"
    data: ({
        percent, status, charging, discharging, onBattery: unplugged, energy, capacity, health, watts, seconds,
        profile: power.current || null, profiles: power.options.map(option => option.value),
        profileMessage: power.message
    })
    // Read the charge, state and time together after UPower finishes updating.
    onDataChanged: Qt.callLater(checkAlert)
    onAvailableChanged: Qt.callLater(checkAlert)
    function checkAlert() {
        if (available && Number.isFinite(battery.percentage))
            BatteryFeedback.update(percent, charging || battery.state === UPowerDeviceState.FullyCharged, critical, seconds)
    }
    symbol: {
        if (charging) return "󰂄"
        if (critical) return "󰂃"
        const levels = ["󰁺","󰁻","󰁼","󰁽","󰁾","󰁿","󰂀","󰂁","󰂂","󰁹"]
        return levels[Math.min(9, Math.floor(percent / 10))]
    }
    panel: Component {
        BatteryPanel {
            info: root.data
            warning: root.critical ? "Critical" : root.low ? "Low battery" : ""
            accent: root.statusColor ?? root.tones.accent
            symbol: root.symbol
            device: root.packs.length === 1 ? root.packs[0].nativePath ?? "" : ""
            power: root.power
            tones: root.tones
        }
    }
}

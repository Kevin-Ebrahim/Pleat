pragma ComponentBehavior: Bound
import QtCore
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Services.UPower
import "../.."

QtObject {
    id: root
    required property string widgetId
    required property Backlight display
    signal refresh()
    property string power: UPower.displayDevice?.ready && UPower.displayDevice.isLaptopBattery
        && UPower.displayDevice.isPresent ? (UPower.onBattery ? "battery" : "ac") : ""
    property bool idle: monitor.isIdle
    property IdleMonitor monitor: IdleMonitor {
        enabled: root.prefs.idleMinutes > 0 && root.display.available
        timeout: Math.max(1, root.prefs.idleMinutes) * 60
        respectInhibitors: true
    }
    property Preferences prefs: Preferences {}
    component Preferences: Settings {
        location: "file:" + Quickshell.statePath(root.widgetId + "-brightness.ini")
        property bool remember: false
        property int idleMinutes: 0
        property string device: ""
        property int ac: -1
        property int battery: -1
        property int restore: -1
        onRememberChanged: root.refresh()
        onIdleMinutesChanged: root.refresh()
    }
    property string source: ""
    property bool wasIdle: false
    onPowerChanged: if (prefs?.remember) refresh()
    onIdleChanged: refresh()

    function setPercent(profile, percent) {
        if (!prefs.remember || !display.available || !power || source !== power) return
        const level = display.clamp(percent * display.maximum / 100)
        // Active levels are saved by observe() only after hardware confirmation.
        if (profile === power) display.setLevel(level)
        else prefs[profile] = level
    }

    // Run only on fresh, confirmed hardware readings. Temporary dimming
    // must never become a saved power preference.
    function observe() {
        if (!display.available || !display.settled) return
        const device = display.name + "/" + display.maximum
        if (prefs.device !== device) {
            source = ""
            wasIdle = false
            prefs.restore = prefs.ac = prefs.battery = -1
            prefs.device = device
        }
        const dim = display.clamp(display.maximum * 0.10)
        const inactive = prefs.idleMinutes > 0 && idle
        let target = display.level
        if (prefs.restore >= 0) {
            // A hardware key or another program may have taken over.
            if (display.level === dim) target = prefs.restore
            else prefs.restore = -1
        }

        const next = prefs.remember ? power : ""
        if (next !== source) {
            const saved = next ? prefs[next] : -1
            if (source && !display.failed) prefs[source] = target
            source = next
            if (saved >= 0) target = saved
        }
        if (source && !display.failed && prefs[source] !== target) prefs[source] = target

        if (inactive && (!wasIdle || prefs.restore >= 0) && target > dim) {
            prefs.restore = target
            target = dim
        } else {
            prefs.restore = -1
        }
        wasIdle = inactive
        if (target !== display.level && !display.failed) display.setLevel(target)
    }
}

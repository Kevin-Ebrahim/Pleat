pragma Singleton
import QtQuick
import Quickshell

QtObject {
    // All battery widgets follow the same UPower display device. Remember
    // the strongest alert across widget reloads and fluctuating readings.
    property int lastAlert: 0

    function update(percent, recharged, critical, seconds) {
        if (recharged) lastAlert = 0
        if (!critical) return
        const alert = percent <= 5 ? 2 : 1
        if (alert <= lastAlert) return
        lastAlert = alert
        const title = alert === 2 ? "Critical battery" : "Low battery"
        const body = seconds ? estimate(seconds, false) : "Plug in your charger."
        Quickshell.execDetached(["notify-send", "--app-name=Pleat", title + " (" + percent + "%)", body])
    }

    function estimate(seconds, charging) {
        if (!seconds) return "Estimating…"
        const minutes = Math.max(1, Math.round(seconds / 60))
        const hours = Math.floor(minutes / 60)
        const rest = minutes % 60
        const time = hours ? hours + "h" + (rest ? " " + rest + "m" : "") : rest + " min"
        return time + (charging ? " to full" : " left")
    }
}

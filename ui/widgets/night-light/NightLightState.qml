pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import "../.."

CommandState {
    id: root
    panel: Component { NightLightPanel { light: root } }

    property Preferences prefs: Preferences {}
    component Preferences: Settings {
        location: "file:" + Quickshell.statePath(root.spec.id + ".ini")
        property bool daily: false
        property int start: 20 * 60
        property int end: 7 * 60
        property int temperature: 0
        property double pauseUntil: 0
        property double overrideUntil: 0
        property bool manualOn: false
    }

    property SystemClock clock: SystemClock { precision: SystemClock.Minutes }
    property date now: clock.date
    readonly property double time: now.getTime()
    readonly property bool paused: prefs.pauseUntil > time
    readonly property int minute: now.getHours() * 60 + now.getMinutes()
    readonly property bool inside: prefs.start < prefs.end
        ? minute >= prefs.start && minute < prefs.end
        : minute >= prefs.start || minute < prefs.end
    readonly property double boundary: prefs.daily ? nextTime(inside ? prefs.end : prefs.start) : 0
    readonly property int preferred: Math.max(slider.min, Math.min(slider.max, prefs.temperature || 4000))
    adjustmentValue: preview ?? (active ? value : preferred)

    function nextTime(minutes) {
        const date = new Date(time)
        if (minutes <= minute) date.setDate(date.getDate() + 1)
        date.setHours(Math.floor(minutes / 60), minutes % 60, 0, 0)
        return date.getTime()
    }

    function format(minutes) {
        return String(Math.floor(minutes / 60)).padStart(2, "0") + ":" + String(minutes % 60).padStart(2, "0")
    }

    function schedule(daily, start, end) {
        if (start === end || busy) return
        prefs.start = start
        prefs.end = end
        prefs.daily = daily
        prefs.overrideUntil = 0
        checkedBoundary = -1
        refresh()
    }

    // Recheck on wake or a local clock change. Act once per schedule window,
    // so a manual change from outside Pleat also lasts until the next edge.
    property double checkedBoundary: -1
    onBoundaryChanged: if (checkedBoundary >= 0 && boundary !== checkedBoundary) refresh()
    onPausedChanged: if (prefs.pauseUntil && !paused) refresh()

    property string intent: ""
    property int pauseMinutes: 0
    property var expected: null
    property bool adjusted: false
    property string error: ""
    readonly property bool busy: writing || !!pending || !!intent || expected !== null
    function toggle() {
        if (busy) return
        if (failed) {
            refresh()
            return
        }
        intent = "toggle"
        refresh()
    }
    function pause(minutes) {
        if (busy || failed || !active) return
        pauseMinutes = minutes
        intent = "pause"
        refresh()
    }

    function rememberOverride() {
        prefs.pauseUntil = 0
        prefs.manualOn = active
        prefs.overrideUntil = active !== inside ? boundary : 0
    }

    onPreviewChanged: if (preview !== null) adjusted = true
    onFailedChanged: if (failed) {
        intent = ""
        expected = null
        adjusted = false
    }

    function desiredState() {
        const changed = checkedBoundary !== boundary
        checkedBoundary = boundary
        if (intent === "toggle") return !active
        if (intent === "pause") return false
        if (paused) return false
        const resume = prefs.pauseUntil > 0
        if (resume) prefs.pauseUntil = 0
        if (!changed && !resume) return active
        if (!prefs.daily) return resume || active
        return prefs.overrideUntil > time ? prefs.manualOn : inside
    }

    function confirmToggle() {
        if (active !== expected) error = "Could not change Night Light"
        else if (intent === "toggle") rememberOverride()
        else if (intent === "pause") {
            const until = time + pauseMinutes * 60000
            prefs.pauseUntil = prefs.daily && inside ? Math.min(until, boundary) : until
        }
        expected = null
        intent = ""
        if (!error && active && hasValue && reading !== preferred) setValue(preferred)
    }

    // Read before using Omarchy's toggle and wait for confirmation before
    // restoring a temperature or starting a pause.
    onObserved: {
        error = ""
        if (expected !== null) {
            confirmToggle()
            return
        }
        if (active && (adjusted || (paused && checkedBoundary === boundary))) rememberOverride()
        adjusted = false
        if (active && hasValue && reading >= slider.min && reading <= slider.max)
            prefs.temperature = reading

        const desired = desiredState()
        if (desired === active) intent = ""
        else {
            expected = desired
            run(spec.action)
        }
    }
}

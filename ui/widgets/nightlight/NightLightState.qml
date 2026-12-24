pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import "../.."

CommandState {
    id: root
    animateIcon: true
    iconColor: paused && !active ? Style.muted : null
    panel: Component { NightLightPanel { light: root } }

    property Preferences prefs: Preferences {}
    component Preferences: Settings {
        location: StatePath.location("night-light", root.spec.id)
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
    readonly property NightLightSchedule plan: NightLightSchedule {
        prefs: root.prefs
        now: root.now
        onDue: {
            root.resetRetries()
            root.refresh()
        }
    }
    readonly property bool paused: plan.paused
    readonly property int preferred: Math.max(slider.min, Math.min(slider.max, prefs.temperature || 4000))
    adjustmentValue: preview ?? (active ? value : preferred)

    function format(minutes) {
        return String(Math.floor(minutes / 60)).padStart(2, "0") + ":" + String(minutes % 60).padStart(2, "0")
    }

    function schedule(daily, start, end) {
        if (start === end || busy) return
        plan.configure(daily, start, end)
    }

    property int failures: 0
    property Timer retry: Timer { onTriggered: root.refresh() }
    function resetRetries() {
        retry.stop()
        failures = 0
        error = ""
    }
    function retryLater() {
        error = "Could not change Night Light"
        if (++failures > 3) return
        retry.interval = 250 * (1 << (failures - 1))
        retry.start()
    }

    property string intent: ""
    property int pauseMinutes: 0
    property var expected: null
    property bool adjusted: false
    property string error: ""
    readonly property bool busy: writing || !!pending || !!intent || expected !== null
    function toggle() {
        if (busy) return
        resetRetries()
        if (failed) {
            refresh()
            return
        }
        intent = "toggle"
        refresh()
    }
    function pause(minutes) {
        if (busy || failed || !active) return
        resetRetries()
        pauseMinutes = minutes
        intent = "pause"
        refresh()
    }

    onPreviewChanged: if (preview !== null) adjusted = true
    onSliderWriteFailed: code => {
        // hyprctl cannot reach Hyprsunset. Stop the drag and recheck before accepting another write.
        if (code !== 3) return
        writes.clear()
        data = {enabled: active}
        Qt.callLater(refresh)
    }
    onFailedChanged: if (failed) {
        if (expected !== null && !intent) retryLater()
        intent = ""
        expected = null
        adjusted = false
    }

    function confirmToggle() {
        const matched = active === expected
        expected = null
        if (!matched) {
            if (intent) error = "Could not change Night Light"
            else retryLater()
            intent = ""
            return
        }
        if (intent === "toggle") plan.manual(active)
        else if (intent === "pause") plan.pause(pauseMinutes)
        else if (plan.desired(active) !== active) {
            // The schedule changed while the command was in flight.
            Qt.callLater(refresh)
            return
        } else plan.confirm()
        resetRetries()
        intent = ""
        if (active && hasValue && reading !== preferred) setValue(preferred)
    }

    // The command toggles, so even a failed write needs a fresh read before retrying.
    property var lastEnabled: null
    onObserved: {
        // The first successful probe establishes the baseline, including after a reload.
        if (lastEnabled !== null && lastEnabled !== active)
            statusFeedback("Night Light", active ? "On" : "Off")
        lastEnabled = active

        if (expected !== null) {
            confirmToggle()
            return
        }
        if (active && (adjusted || (paused && plan.handled === plan.boundary))) {
            plan.manual(active)
            resetRetries()
        }
        adjusted = false
        if (!failures && active && hasValue && reading >= slider.min && reading <= slider.max)
            prefs.temperature = reading

        const desired = intent === "toggle" ? !active : intent === "pause" ? false : plan.desired(active)
        if (desired === active) {
            plan.confirm()
            intent = ""
            if (failures && active && hasValue && reading !== preferred) setValue(preferred)
            resetRetries()
        } else if (!retry.running && failures <= 3) {
            expected = desired
            run(spec.action)
        }
    }
}

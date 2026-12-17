import QtQuick

QtObject {
    required property var prefs
    required property date now
    signal due()

    readonly property double time: now.getTime()
    readonly property bool paused: prefs.pauseUntil > time
    readonly property int minute: now.getHours() * 60 + now.getMinutes()
    readonly property bool inside: prefs.start < prefs.end
        ? minute >= prefs.start && minute < prefs.end
        : minute >= prefs.start || minute < prefs.end
    readonly property double boundary: prefs.daily ? nextTime(inside ? prefs.end : prefs.start) : 0

    property double handled: -1
    readonly property bool expired: prefs.pauseUntil > 0 && !paused
    // Each new window gets its own attempts, even if the last one never succeeded.
    onBoundaryChanged: Qt.callLater(due)
    onPausedChanged: if (!paused && prefs.pauseUntil > 0) due()

    function nextTime(minutes) {
        const date = new Date(time)
        if (minutes <= minute) date.setDate(date.getDate() + 1)
        date.setHours(Math.floor(minutes / 60), minutes % 60, 0, 0)
        return date.getTime()
    }

    function configure(daily, start, end) {
        handled = -1
        prefs.start = start
        prefs.end = end
        prefs.daily = daily
        prefs.overrideUntil = 0
        Qt.callLater(due)
    }

    // Once confirmed, leave external adjustments alone until the next edge.
    function desired(active) {
        if (handled === boundary && !expired) return active
        if (paused) return false
        if (!prefs.daily) return expired || active
        return prefs.overrideUntil > time ? prefs.manualOn : inside
    }

    function confirm() {
        if (expired) prefs.pauseUntil = 0
        handled = boundary
    }

    function manual(active) {
        prefs.pauseUntil = 0
        prefs.manualOn = active
        prefs.overrideUntil = active !== inside ? boundary : 0
        confirm()
    }

    function pauseEnd(minutes) {
        const until = time + minutes * 60000
        return prefs.daily && inside ? Math.min(until, boundary) : until
    }

    function pause(minutes) {
        prefs.pauseUntil = pauseEnd(minutes)
        confirm()
    }
}

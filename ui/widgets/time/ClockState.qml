pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

WidgetState {
    id: root
    property WidgetState anchor: null
    readonly property bool calendar: spec.source === "calendar"
    readonly property string configured: spec.format ?? (calendar ? "dd" : "HH:mm")
    readonly property string format: swappedFor === configured ? alternate(configured) : configured
    readonly property string dateFormat: spec.date_format ?? "dddd, d MMMM yyyy"
    readonly property bool twelveHour: /[aA]/.test(format.replace(/'(?:[^']|'')*'/g, ""))
    property string swappedFor: ""
    property string zone: ""
    property WidgetStore store: WidgetStore { spec: root.spec }
    property SystemClock clock: SystemClock {
        precision: root.format.includes("s") ? SystemClock.Seconds : SystemClock.Minutes
    }
    property ZonedTime reading: ZonedTime { zone: root.zone; instant: root.clock.date }
    readonly property date today: reading.day
    suffix: reading.format(format)
    // Measure two digits without changing the configured clock or its literals.
    readonly property string padded: format.replace(/'(?:[^']|'')*'|h+|H+|m+|s+/g,
        token => token.length === 1 ? token + token : token)
    labelSample: {
        if (calendar || (reading.ready && padded === format)) return ""
        // Reserve the clock's slot while the named zone loads. Only the
        // measurement uses local time, never the displayed reading.
        const sample = reading.ready ? reading.format(padded) : Qt.formatDateTime(clock.date, padded)
        return sample.replace(/[0-9]/g, "8")
    }
    data: ({date: reading.ready ? Qt.formatDate(today, dateFormat) : "—", time: calendar ? Qt.formatTime(today, "HH:mm") : suffix})
    compactPanel: panel
    panel: Component {
        ClockPanel {
            source: root
            clock: !root.calendar ? root : root.anchor?.spec.source === "clock" ? root.anchor : null
        }
    }

    Component.onCompleted: {
        if (calendar) return
        const saved = store.load({})
        zone = saved.zone ?? ""
        swappedFor = saved.swappedFor ?? ""
    }
    function setZone(value) {
        zone = value
        store.save({zone, swappedFor})
    }
    onActionRequested: {
        swappedFor = swappedFor === configured ? "" : configured
        store.save({zone, swappedFor})
    }

    // Keep date tokens, separators, seconds and quoted Qt literals intact.
    function alternate(pattern) {
        const tokens = pattern.match(/'(?:[^']|'')*'|[aA][pP]?|[hH]+|[msz]+|./g)
        if (!tokens.some(t => /^[hH]/.test(t))) return pattern
        const twelve = tokens.some(t => /^[aA]/.test(t))
        let end = -1
        for (let i = 0; i < tokens.length; i++) {
            const token = tokens[i]
            if (/^[hH]/.test(token)) tokens[i] = twelve ? "HH" : "h"
            if (/^[hHmsz]/.test(token)) end = i
            if (/^[aA]/.test(token)) {
                tokens[i] = ""
                if (tokens[i - 1] === " ") tokens[i - 1] = ""
            }
        }
        if (!twelve && end >= 0) tokens[end] += " AP"
        return tokens.join("").trim()
    }
}

import QtQuick
import Quickshell.Io
import "../.."

Process {
    id: root
    required property string zone
    required property date instant
    readonly property double minute: Math.floor(instant.getTime() / 60000)
    readonly property bool known: zone !== "" && TimeZones.zones.includes(zone)
    property string requested: ""
    property string result: ""
    property bool failed: false
    readonly property bool unavailable: !!zone && zone !== "UTC" &&
        (TimeZones.failed || (TimeZones.zones.length > 0 && !known) || (requested === zone && failed))
    readonly property string offset: zone === "UTC" ? "+00:00" : known && requested === zone ? result : ""
    readonly property int minutes: offset ? (Number(offset.slice(1, 3)) * 60 + Number(offset.slice(4)))
        * (offset[0] === "-" ? -1 : 1) : 0

    // Ask tzdata for the offset once per minute, even on clocks showing seconds.
    function refresh() {
        if (!known || running) return
        if (requested !== zone) {
            result = ""
            failed = false
        }
        requested = zone
        exec(["env", "TZ=" + zone, "date", "-d", "@" + minute * 60, "+%:z"])
    }
    onKnownChanged: Qt.callLater(refresh)
    onZoneChanged: Qt.callLater(refresh)
    onMinuteChanged: if (known) Qt.callLater(refresh)
    onExited: if (requested !== zone) Qt.callLater(refresh)
    stdout: StdioCollector {
        onStreamFinished: {
            const value = text.trim()
            root.result = /^[+-]\d\d:\d\d$/.test(value) ? value : ""
            root.failed = !root.result
        }
    }

    // A JS Date would reinterpret a remote wall time in the machine's local
    // daylight-saving gap. Give Qt the ISO timestamp with its explicit offset.
    readonly property date wall: new Date(instant.getTime() + minutes * 60000)
    readonly property date day: offset ? new Date(wall.getUTCFullYear(), wall.getUTCMonth(), wall.getUTCDate(), 12) : instant
    function format(pattern) {
        if (!zone) return Qt.formatDateTime(instant, pattern)
        return offset ? Qt.formatDateTime(wall.toISOString().slice(0, -1) + offset, pattern) : "—"
    }
}

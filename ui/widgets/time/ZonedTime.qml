import QtQuick
import Quickshell.Io
import "../.."
import "WorldTime.js" as Time

Process {
    required property string zone
    required property date instant
    readonly property double minute: Math.floor(instant.getTime() / 60000)
    readonly property bool named: !!zone && zone !== "UTC"
    readonly property var city: named ? TimeZones.catalog?.cities[zone] : null
    readonly property bool fallback: named && !city && (TimeZones.loadFailed || !!TimeZones.catalog)
    readonly property bool known: fallback && TimeZones.zones.includes(zone)
    property string requested: ""
    property double requestedMinute: -1
    property string result: ""
    property bool failed: false
    readonly property bool unavailable: fallback && (TimeZones.failed ||
        (TimeZones.zones.length > 0 && !known) || (requested === zone && failed))
    readonly property bool ready: !named || !!city || (known && requested === zone && !!result)
    readonly property int minutes: {
        if (city) return Time.offset(city, minute)
        if (!named || !ready) return 0
        return (Number(result.slice(1, 3)) * 60 + Number(result.slice(4))) * (result[0] === "-" ? -1 : 1)
    }
    readonly property string offset: zone && ready ? Time.isoOffset(minutes) : ""

    function refresh() {
        if (!known || running) return
        if (requested !== zone) {
            result = ""
            failed = false
        }
        requested = zone
        requestedMinute = minute
        exec(["env", "TZ=" + zone, "date", "-d", "@" + minute * 60, "+%:z"])
    }
    onNamedChanged: {
        if (named) TimeZones.acquire()
        else TimeZones.release()
    }
    Component.onDestruction: if (named) TimeZones.release()
    onZoneChanged: Qt.callLater(refresh)
    onKnownChanged: if (known) Qt.callLater(refresh)
    onMinuteChanged: if (known) Qt.callLater(refresh)
    stdout: StdioCollector { id: output }
    onExited: code => {
        const value = output.text.trim()
        result = code === 0 && /^[+-]\d\d:\d\d$/.test(value) ? value : ""
        failed = !result
        if (requested !== zone || requestedMinute !== minute) Qt.callLater(refresh)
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

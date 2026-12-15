pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

FileView {
    id: root
    property var zones: []
    property bool failed: false

    function city(zone) { return zone.split("/").pop().replace(/_/g, " ") }

    path: "/usr/share/zoneinfo/zone.tab"
    onLoaded: {
        zones = text().split("\n").filter(line => line && !line.startsWith("#"))
            .map(line => line.split("\t")[2]).filter(Boolean)
            .sort((a, b) => root.city(a).localeCompare(root.city(b)))
    }
    onLoadFailed: failed = true

    property var catalog: null
    property bool requested: false
    property bool loadFailed: false
    readonly property bool loading: lookup.running
    property SystemClock clock: SystemClock { precision: SystemClock.Minutes }
    property double minute: Math.floor(clock.date.getTime() / 60000)
    property double previous: 0
    property double loadedAt: 0

    function ensure() {
        if (!requested || loadFailed) refresh()
    }
    function refresh() {
        requested = true
        previous = minute
        if (!lookup.running) lookup.running = true
    }
    onMinuteChanged: {
        if (!requested) return
        const newDay = Math.floor(minute / 1440) !== Math.floor(previous / 1440)
        if (loadFailed || newDay || Math.abs(minute - previous) >= 60) refresh()
        previous = minute
    }
    property FileView localZone: FileView {
        path: root.requested ? "/etc/localtime" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: {
            reload()
            root.refresh()
        }
    }
    property Process lookup: Process {
        command: ["timeout", "10", Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "world-zones"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            let next
            try { next = code === 0 ? JSON.parse(output.text) : null }
            catch (error) { next = null }
            root.loadFailed = !next?.cities?.[next.local]?.rules?.length
                || Object.values(next.cities).some(city => !city?.rules?.length)
            if (!root.loadFailed) {
                root.loadedAt = root.minute
                root.catalog = next
            } else if (Math.abs(root.minute - root.loadedAt) > 2 * 1440) {
                // Rules cover four days either side of now. Reserve two for previews.
                root.catalog = null
            }
        }
    }
}

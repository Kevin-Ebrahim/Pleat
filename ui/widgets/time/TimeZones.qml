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
    property int users: 0
    property bool dirty: true
    property bool loadFailed: false
    readonly property bool loading: lookup.running
    property SystemClock clock: SystemClock { precision: SystemClock.Minutes }
    property double minute: Math.floor(clock.date.getTime() / 60000)
    property double previous: 0
    property double loadedAt: 0

    function acquire() {
        if (!users) previous = minute
        ++users
        if (loadFailed && !lookup.running) dirty = true
        load()
    }
    function release() {
        --users
    }
    function invalidate() {
        dirty = true
        load()
    }
    function load() {
        if (!users || !dirty || lookup.running) return
        dirty = false
        lookup.running = true
    }
    onMinuteChanged: {
        const newDay = Math.floor(minute / 1440) !== Math.floor(previous / 1440)
        if (loadFailed || newDay || Math.abs(minute - previous) >= 60) invalidate()
        previous = minute
    }

    // A file watch follows the old target when /etc/localtime is replaced.
    // Watch its directory too, as we do for symlinked icon assets.
    readonly property string localPath: "/etc/localtime"
    readonly property bool watching: users > 0 || !!catalog
    property Instantiator localZone: Instantiator {
        model: root.watching ? [root.localPath, root.localPath.slice(0, root.localPath.lastIndexOf("/"))] : []
        delegate: FileView {
            required property string modelData
            path: modelData
            watchChanges: true
            printErrors: false
            onFileChanged: Qt.callLater(root.invalidate)
        }
    }
    property Process lookup: Process {
        command: ["timeout", "10", Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "world-zones"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            // Coalesce invalidations during a lookup and discard its obsolete result.
            if (root.dirty) {
                Qt.callLater(root.load)
                return
            }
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

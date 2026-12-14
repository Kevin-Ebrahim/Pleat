pragma Singleton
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
}

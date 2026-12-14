pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

Column {
    id: root
    required property var world
    readonly property var tones: world.tones
    property bool searching: false
    property var zones: []
    property bool failed: false
    spacing: 10

    readonly property Component panelHeader: searching ? searchHeader : null
    Component {
        id: searchHeader
        Item {
            PanelIconButton {
                x: -8
                tones: root.tones
                label: "Back"
                icon: "󰅁"; fallback: "‹"
                size: 22
                onActivated: root.closeSearch()
                Keys.onEscapePressed: root.closeSearch()
            }
            Text {
                x: 29; height: parent.height
                verticalAlignment: Text.AlignVCenter
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                color: root.tones.ink
                text: "Add city"
            }
        }
    }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    FileView {
        path: "/usr/share/zoneinfo/zone.tab"
        onLoaded: {
            root.zones = text().split("\n").filter(line => line && !line.startsWith("#"))
                .map(line => line.split("\t")[2]).filter(Boolean)
                .sort((a, b) => root.city(a).localeCompare(root.city(b)))
        }
        onLoadFailed: root.failed = true
    }
    function city(zone) { return zone.split("/").pop().replace(/_/g, " ") }
    function difference(offset, local) {
        const minutes = offset + local.getTimezoneOffset()
        if (!minutes) return "Same time"
        const day = Math.floor((local.getHours() * 60 + local.getMinutes() + minutes) / 1440)
        const hours = Math.floor(Math.abs(minutes) / 60)
        const rest = Math.abs(minutes) % 60
        return (day > 0 ? "Tomorrow · " : day < 0 ? "Yesterday · " : "")
            + (hours ? hours + "h " : "") + (rest ? rest + "m " : "") + (minutes < 0 ? "behind" : "ahead")
    }
    function closeSearch() {
        searching = false
        picker.reset()
        addCity.forceActiveFocus()
    }
    Keys.onEscapePressed: event => {
        if (searching) closeSearch()
        else event.accepted = false
    }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 14
        color: root.tones.ink
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    Item {
        visible: !root.searching
        width: parent.width; height: 30
        Label { anchors.verticalCenter: parent.verticalCenter; text: "Local time" }
        Label {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            color: root.tones.accent
            font.pixelSize: 19
            text: Qt.formatTime(clock.date, "HH:mm")
        }
    }
    Rectangle { visible: !root.searching; width: parent.width; height: 1; color: root.tones.line }
    Repeater {
        model: root.world.cities
        delegate: Item {
            id: row
            required property string modelData
            property string time: "…"
            property string detail: ""
            width: root.width; height: 44
            visible: !root.searching
            function refresh() {
                if (root.failed || (root.zones.length && !root.zones.includes(modelData))) {
                    time = "—"
                    detail = "Time zone unavailable"
                } else if (!query.running && root.zones.includes(modelData))
                    query.exec(["env", "TZ=" + modelData, "date", "-d", "@" + Math.floor(clock.date.getTime() / 1000), "+%R %z"])
            }
            Component.onCompleted: refresh()
            Connections { target: clock; function onDateChanged() { row.refresh() } }
            Connections {
                target: root
                function onZonesChanged() { row.refresh() }
                function onFailedChanged() { row.refresh() }
            }
            Process {
                id: query
                stdout: StdioCollector {
                    onStreamFinished: {
                        const fields = text.trim().split(" ")
                        if (!/^[+-][0-9]{4}$/.test(fields[1])) {
                            row.time = "—"
                            row.detail = "Time unavailable"
                            return
                        }
                        const zone = fields[1]
                        const offset = (Number(zone.slice(1, 3)) * 60 + Number(zone.slice(3))) * (zone[0] === "-" ? -1 : 1)
                        row.time = fields[0]
                        row.detail = root.difference(offset, clock.date)
                    }
                }
            }
            Label { width: row.width - 92; text: root.city(row.modelData) }
            Label {
                y: 23; width: row.width - 31
                text: row.detail
                font.pixelSize: root.width < 240 ? 10 : 12
                color: root.tones.muted
            }
            Label { anchors.right: remove.left; anchors.rightMargin: 6; text: row.time }
            PanelIconButton {
                id: remove
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                tones: root.tones
                label: "Remove " + root.city(row.modelData)
                icon: "󰅖"; fallback: "×"
                size: 15
                onActivated: root.world.update(root.world.cities.filter(zone => zone !== row.modelData))
            }
        }
    }
    PanelButton {
        id: addCity
        width: parent.width; height: 34
        visible: !root.searching
        label: "+ Add city"
        tones: root.tones
        labelColor: tones.accent
        backgroundColor: Qt.alpha(tones.ink, 0.065)
        onActivated: {
            root.searching = true
            picker.searchField.input.forceActiveFocus()
        }
    }
    SearchList {
        id: picker
        visible: root.searching
        width: parent.width
        widget: root.world
        hint: "Search cities"
        entries: visible ? root.zones.filter(zone => !root.world.cities.includes(zone)) : []
        labelFor: zone => zone.replace(/_/g, " ")
        emptyMessage: root.failed ? "Install tzdata to add cities." : "No more cities"
        onChosen: zone => {
            root.world.update([...root.world.cities, zone])
            root.closeSearch()
        }
        delegate: DeviceRow {
            tones: root.tones
            label: root.city(entry)
            status: root.width < 240 ? "" : entry.split("/")[0]
            highlighted: false
            icon: "󰐕"; fallback: "+"
            scrolling: picker.scrolling
            onPressed: picker.stopScroll()
            onActivated: picker.chosen(entry)
        }
    }
}

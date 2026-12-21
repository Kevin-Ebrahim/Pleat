pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "WorldTime.js" as Time

SearchList {
    id: root
    property var cities: null
    property bool jump: false
    property double instant: 0
    property bool clockMode: false
    property string selection: ""
    property string localZone: ""
    property var excluded: []
    signal back(bool byPointer)
    signal picked(string zone, bool byPointer)
    onChosen: (zone, pointer) => picked(zone, pointer)

    readonly property Component panelHeader: Component {
        Item {
            PanelBackButton {
                id: backButton
                tones: root.tones
                onActivated: byPointer => root.back(byPointer)
            }
            PanelTitle {
                tones: root.tones
                x: backButton.titleX; width: parent.width - x
                text: root.clockMode ? "Time zone" : root.jump ? "Jump to city" : "Add city"
            }
        }
    }

    hint: clockMode && width >= 240 ? "Search cities or time zones" : "Search cities"
    entries: {
        if (!visible) return []
        if (!clockMode) return TimeZones.zones.filter(zone => cities?.[zone] && !excluded.includes(zone))
        const first = ["", "UTC"]
        if (TimeZones.zones.includes(selection)) first.splice(1, 0, selection)
        return [...first, ...TimeZones.zones.filter(zone => zone !== selection)]
    }
    // Only starting or clearing a query changes this binding while typing.
    readonly property bool filtering: query.length > 0
    readonly property var labels: filtering ? entries.map(zone => {
        if (!zone) return "automatic"
        const name = zone + " " + zone.replace(/_/g, " ")
        const city = cities?.[zone]
        if (!city) return name.toLowerCase()
        const minutes = Time.offset(city, instant)
        return [name, city.country, Time.utc(minutes), Time.utc(minutes, false)].join(" ").toLowerCase()
    }) : []
    searchText: (zone, index) => labels[index] ?? ""
    emptyMessage: TimeZones.failed ? "Install tzdata to add cities." : "No more cities"
    delegate: DeviceRow {
        searchList: root
        tones: root.tones
        label: entry ? TimeZones.city(entry) : "Automatic"
        status: !entry ? root.localZone : root.width < 240 || entry === "UTC" ? ""
            : root.cities ? Time.utc(Time.offset(root.cities[entry], root.instant)) : entry.split("/")[0]
        connected: root.clockMode && root.selection === entry
        highlighted: connected
        icon: !root.clockMode ? "󰐕" : connected ? "󰄬" : "󰇧"
        fallback: !root.clockMode ? "+" : connected ? "✓" : "○"
    }
}

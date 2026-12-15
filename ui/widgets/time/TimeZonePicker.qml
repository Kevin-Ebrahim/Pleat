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
    onChosen: zone => picked(zone, false)

    readonly property Component panelHeader: Component {
        Item {
            PanelIconButton {
                x: -8
                tones: root.tones
                label: "Back"
                icon: "󰅁"; fallback: "‹"
                size: 22
                onActivated: root.back(pointerActivation)
                Keys.onEscapePressed: root.back(false)
            }
            Text {
                x: 29; height: parent.height
                verticalAlignment: Text.AlignVCenter
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                color: root.tones.ink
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
    labelFor: zone => {
        if (!zone) return "Automatic"
        const name = zone + " " + zone.replace(/_/g, " ")
        if (!cities) return name
        const minutes = Time.offset(cities[zone], instant)
        return [name, cities[zone].country, Time.utc(minutes), Time.utc(minutes, false)].join(" ")
    }
    emptyMessage: TimeZones.failed ? "Install tzdata to add cities." : "No more cities"
    delegate: DeviceRow {
        tones: root.tones
        label: entry ? TimeZones.city(entry) : "Automatic"
        status: !entry ? root.localZone : root.width < 240 || entry === "UTC" ? ""
            : root.cities ? Time.utc(Time.offset(root.cities[entry], root.instant)) : entry.split("/")[0]
        connected: root.clockMode && root.selection === entry
        highlighted: connected
        icon: !root.clockMode ? "󰐕" : connected ? "󰄬" : "󰇧"
        fallback: !root.clockMode ? "+" : connected ? "✓" : "○"
        hoverEnabled: root.hoverEnabled
        onPressed: root.stopScroll()
        onActivated: root.picked(entry, pointerActivation)
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Column {
    id: root
    required property var world
    readonly property var tones: world.tones
    property bool searching: false
    spacing: 10

    readonly property Component panelHeader: searching ? picker.panelHeader : null
    SystemClock { id: clock; precision: SystemClock.Minutes }
    function difference(offset, local) {
        const minutes = offset + local.getTimezoneOffset()
        if (!minutes) return "Same time"
        const day = Math.floor((local.getHours() * 60 + local.getMinutes() + minutes) / 1440)
        const hours = Math.floor(Math.abs(minutes) / 60)
        const rest = Math.abs(minutes) % 60
        return (day > 0 ? "Tomorrow · " : day < 0 ? "Yesterday · " : "")
            + (hours ? hours + "h " : "") + (rest ? rest + "m " : "") + (minutes < 0 ? "behind" : "ahead")
    }
    function closeSearch(byPointer = false) {
        searching = false
        picker.reset()
        if (byPointer) forceActiveFocus()
        else addCity.forceActiveFocus()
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
            width: root.width; height: 44
            visible: !root.searching
            ZonedTime { id: reading; zone: row.modelData; instant: clock.date }
            Label { width: row.width - 92; text: TimeZones.city(row.modelData) }
            Label {
                y: 23; width: row.width - 31
                text: reading.offset ? root.difference(reading.minutes, clock.date)
                    : reading.unavailable ? "Time zone unavailable" : ""
                font.pixelSize: root.width < 240 ? 10 : 12
                color: root.tones.muted
            }
            Label { anchors.right: remove.left; anchors.rightMargin: 6; text: reading.format("HH:mm") }
            PanelIconButton {
                id: remove
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                tones: root.tones
                label: "Remove " + TimeZones.city(row.modelData)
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
    TimeZonePicker {
        id: picker
        visible: root.searching
        width: parent.width
        widget: root.world
        excluded: root.world.cities
        onBack: byPointer => root.closeSearch(byPointer)
        onPicked: (zone, byPointer) => {
            root.world.update([...root.world.cities, zone])
            root.closeSearch(byPointer)
        }
    }
}

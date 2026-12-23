pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."

SearchList {
    id: root
    required property var weather
    widget: weather
    hint: "Search cities"
    emptyMessage: "Type a city name to find its forecast."
    noMatchesMessage: query.length < 2 ? "Type at least two characters."
        : delay.running || search.running ? "Searching…"
        : failed ? "Search failed. Press Enter to retry." : "No cities found"
    rowHeight: 52
    rowSpacing: 2
    searchText: null
    keyFor: city => city.id
    entries: query ? matches : weather.choices
    property var matches: []
    property bool failed: false
    Connections {
        target: root.searchField
        function onAccepted() {
            if (root.failed) delay.restart()
        }
    }
    onQueryChanged: {
        delay.stop()
        failed = false
        matches = []
        if (search.running) search.running = false
        if (query.length < 2) return
        const cached = weather.searches.find(item => item.query === query)
        if (cached) matches = cached.cities
        else delay.start()
    }
    Timer {
        id: delay
        interval: 300
        onTriggered: {
            if (search.running) return
            search.term = root.query
            search.exec([root.weather.executable, "weather-cities", "--", search.term])
        }
    }
    Process {
        id: search
        property string term
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (term !== root.query) {
                if (root.query.length >= 2 && !root.matches.length && !delay.running) delay.start()
                return
            }
            let cities
            try { cities = code === 0 ? JSON.parse(output.text) : null }
            catch (error) { cities = null }
            root.failed = !Array.isArray(cities)
            root.matches = root.failed ? [] : cities
            if (root.matches.length)
                root.weather.searches = [{query: term, cities}, ...root.weather.searches].slice(0, 8)
        }
    }
    delegate: FocusScope {
        id: row
        required property int index
        required property var entry
        readonly property bool current: entry.id === root.weather.location?.id
        readonly property string detail: entry.id === 0 ? "Configured location"
            : [entry.admin1, entry.country].filter(Boolean).join(", ")
        width: root.width
        height: Math.max(root.rowHeight, labels.implicitHeight + 12)
        function removeCity() {
            if (!remove.visible) return
            const id = entry.id
            root.searchField.input.forceActiveFocus()
            root.weather.removeCity(id)
        }
        Keys.onDeletePressed: removeCity()
        PanelIconButton {
            id: remove
            visible: !root.query && row.entry.id !== 0
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            activeFocusOnTab: false
            tones: root.tones
            hoverEnabled: root.hoverEnabled
            icon: "󰅖"; fallback: "×"; size: 16
            label: "Remove " + row.entry.name
            onActivated: row.removeCity()
        }
        PanelButton {
            id: choose
            focus: true
            width: parent.width - (remove.visible ? remove.width + 2 : 0)
            height: parent.height
            tones: root.tones
            hoverEnabled: root.hoverEnabled
            activeFocusOnTab: false
            label: ""
            Accessible.name: [row.entry.name, row.detail].join(", ")
            Accessible.selected: row.current
            onActivated: byPointer => root.choose(root.results[row.index], byPointer)
            Column {
                id: labels
                x: Style.rowInset
                width: parent.width - x * 2 - (row.current ? 22 : 0)
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Text {
                    id: city
                    width: parent.width
                    text: row.entry.name
                    textFormat: Text.PlainText
                    wrapMode: row.activeFocus ? Text.Wrap : Text.NoWrap
                    elide: Text.ElideRight
                    font.family: root.tones.family
                    font.pixelSize: 14
                    color: row.current ? root.tones.accent : root.tones.ink
                }
                Text {
                    id: region
                    visible: !!text
                    width: parent.width
                    text: row.detail
                    textFormat: Text.PlainText
                    wrapMode: row.activeFocus ? Text.Wrap : Text.NoWrap
                    elide: Text.ElideRight
                    font.family: root.tones.family
                    font.pixelSize: 11
                    color: root.tones.muted
                }
            }
            Glyph {
                visible: row.current
                anchors.right: parent.right
                anchors.rightMargin: Style.rowInset
                anchors.verticalCenter: parent.verticalCenter
                size: 16
                tint: root.tones.accent
                icon: "󰄬"
                fallback: "✓"
            }
            PanelHint {
                tones: root.tones
                label: choose.Accessible.name
                requested: (city.truncated || region.truncated) && choose.hovered && !choose.pressed
            }
        }
    }
}

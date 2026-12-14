pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "WorldTime.js" as Time

Column {
    id: root
    required property var world
    readonly property var tones: world.tones
    readonly property bool animate: tones.motionEnabled && !Style.reduced
    property bool searching: false
    property bool globe: false
    property var catalog: null
    readonly property string local: catalog?.local ?? ""
    readonly property var cities: catalog?.cities ?? ({})
    readonly property string home: world.cities.includes(world.home) && cities[world.home] ? world.home : local
    readonly property var order: {
        if (!cities[home] || !cities[local]) return []
        const pinned = home === local ? [home] : [home, local]
        return pinned.concat(world.cities.filter(id => cities[id] && !pinned.includes(id)))
    }
    readonly property bool twelve: world.twelveHour
    readonly property double live: Math.floor(clock.date.getTime() / 60000)
    property double preview: -1
    readonly property double instant: preview < 0 ? live : preview
    readonly property double homeTime: cities[home] ? Time.wall(cities[home], instant) : 0
    readonly property double homeDay: Math.floor(homeTime / 1440) * 1440
    readonly property string shared: preview < 0 ? "" : Time.sharedHours(order.map(id => cities[id]), homeDay, twelve)
    property bool returning: false
    spacing: 8

    SystemClock { id: clock; precision: SystemClock.Minutes }
    Process {
        id: zones
        command: [Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "world-zones"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim()) root.catalog = JSON.parse(text)
            }
        }
    }
    readonly property int today: Math.floor(live / 1440)
    onTodayChanged: if (catalog) zones.running = true
    Connections {
        target: root.world
        function onRefresh() {
            root.searching = root.globe = false
            root.resetTime(false)
            picker.reset()
        }
    }
    function resetTime(pointer) {
        returning = pointer && animate
        preview = -1
        if (globe) mapView.view.forceActiveFocus()
        else forceActiveFocus()
    }
    function seek(minute) {
        returning = false
        preview = Math.max(live - 2880, Math.min(live + 2880, minute))
    }
    function shift(event, direction) {
        const step = event.modifiers & Qt.ShiftModifier ? 60 : 15
        seek(instant + direction * step)
    }
    function openSearch() {
        searching = true
        picker.searchField.input.forceActiveFocus()
    }
    function closeSearch(pointer) {
        searching = false
        picker.reset()
        if (globe) mapView.view.forceActiveFocus()
        else if (pointer) forceActiveFocus()
        else addCity.forceActiveFocus()
    }
    function addCityId(id) {
        undo.stop()
        if (id !== local && !world.cities.includes(id)) world.update([...world.cities, id])
    }
    function remove(id) {
        forceActiveFocus()
        undo.cities = world.cities
        undo.home = world.home
        world.update(world.cities.filter(zone => zone !== id), home === id ? "" : world.home)
        undo.restart()
    }
    Timer {
        id: undo
        property var cities
        property string home
        interval: 5000
    }
    function pin(id) {
        undo.stop()
        forceActiveFocus()
        world.update(world.cities, id === local ? "" : id)
    }

    readonly property int rowHeight: 74
    property int dragged: -1
    property int targetRow: -1
    property real dragY: 0
    readonly property int firstMovable: home === local ? 1 : 2
    function moveCity(from, to, keyboard = false) {
        dragged = -1
        if (from === to || from < firstMovable || to < firstMovable || to >= order.length) return
        undo.stop()
        const ids = world.cities.slice()
        const target = ids.indexOf(order[to])
        const source = ids.indexOf(order[from])
        ids.splice(target, 0, ids.splice(source, 1)[0])
        world.update(ids)
        if (keyboard) (rows.itemAt(to) as WorldCity)?.focusTime()
    }
    Keys.onEscapePressed: event => {
        if (searching) closeSearch(false)
        else if (globe) { globe = false; forceActiveFocus() }
        else if (preview >= 0) resetTime(false)
        else event.accepted = false
    }
    Keys.onLeftPressed: event => { if (!searching && !globe) shift(event, -1) }
    Keys.onRightPressed: event => { if (!searching && !globe) shift(event, 1) }

    readonly property Component panelHeader: searching ? picker.panelHeader : heading
    Component {
        id: heading
        Item {
            PanelIconButton {
                x: -8
                visible: root.globe
                tones: root.tones
                label: "Back"
                icon: "󰅁"; fallback: "‹"; size: 22
                onActivated: { root.globe = false; root.forceActiveFocus() }
            }
            Text {
                x: root.globe ? 29 : 0
                width: parent.width - x - actions.width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.preview < 0 ? root.world.title
                    : (width < 130 ? "" : "Preview ") + (root.instant < root.live ? "−" : "+") + Time.duration(root.instant - root.live)
                textFormat: Text.PlainText
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 12
                elide: Text.ElideRight
                color: root.tones.ink
            }
            Row {
                id: actions
                anchors.right: parent.right
                spacing: 4
                PanelButton {
                    visible: root.preview >= 0
                    height: 32
                    label: "Now"
                    tones: root.tones
                    labelColor: tones.accent
                    backgroundColor: Qt.alpha(tones.accent, 0.12)
                    onActivated: root.resetTime(pointerActivation)
                    Keys.onEscapePressed: root.resetTime(false)
                }
                PanelIconButton {
                    visible: !root.globe && !!root.catalog
                    tones: root.tones
                    label: "Globe"
                    icon: "󰇧"; fallback: "◎"
                    onActivated: root.globe = true
                }
            }
        }
    }
    Text {
        visible: !root.catalog
        text: zones.running ? "Loading cities…" : "Time zones unavailable"
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: 13
    }
    Item {
        width: parent.width
        height: root.order.length * root.rowHeight
        visible: !root.searching && !root.globe
        Repeater {
            id: rows
            model: root.order
            delegate: WorldCity { panel: root }
        }
    }
    Row {
        visible: !root.searching && !root.globe && !!root.catalog
        width: parent.width
        spacing: 8
        PanelButton {
            id: addCity
            width: parent.width - (undo.running ? restore.width + 8 : 0)
            height: 34
            label: "+ Add city"
            tones: root.tones
            labelColor: tones.accent
            backgroundColor: Qt.alpha(tones.ink, 0.065)
            onActivated: root.openSearch()
        }
        PanelButton {
            id: restore
            visible: undo.running
            height: 34
            label: "Undo"
            tones: root.tones
            backgroundColor: Qt.alpha(tones.ink, 0.065)
            onActivated: { undo.stop(); root.world.update(undo.cities, undo.home) }
        }
    }
    Loader {
        id: mapView
        width: parent.width
        active: root.globe
        visible: active && !root.searching
        readonly property WorldGlobe view: item as WorldGlobe
        sourceComponent: WorldGlobe { panel: root }
        onLoaded: view.forceActiveFocus()
    }
    TimeZonePicker {
        id: picker
        visible: root.searching
        width: parent.width
        widget: root.world
        cities: root.cities
        instant: root.instant
        jump: root.globe
        excluded: root.globe ? [] : root.order
        onBack: byPointer => root.closeSearch(byPointer)
        onPicked: (zone, byPointer) => {
            if (root.globe) mapView.view.select(zone)
            else root.addCityId(zone)
            root.closeSearch(byPointer)
        }
    }
}

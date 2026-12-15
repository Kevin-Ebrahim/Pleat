pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "WorldTime.js" as Time

Item {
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
    property Item globeOrigin
    property real reveal: 0
    readonly property real globeSize: Math.min(width, 300)
    readonly property int pendingRows: world.cities.length + Number(!world.cities.includes(world.spec.local_zone))
    implicitHeight: searching ? picker.implicitHeight : !catalog ? loading.height
        : list.implicitHeight + (mapView.implicitHeight - list.implicitHeight) * reveal

    function showGlobe(open, pointer) {
        morph.stop()
        globe = open
        if (pointer && animate) {
            morph.to = open ? 1 : 0
            morph.duration = open ? 250 : 200
            morph.start()
        } else {
            reveal = open ? 1 : 0
        }
        if (open) mapView.view.forceActiveFocus()
        else forceActiveFocus()
    }
    NumberAnimation {
        id: morph
        target: root; property: "reveal"
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.22, 0.72, 0.24, 1, 1, 1]
    }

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
            root.searching = false
            root.showGlobe(false, false)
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
        if (morph.running) showGlobe(globe, false)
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
        else if (globe) showGlobe(false, false)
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
                visible: root.reveal > 0
                enabled: root.globe
                opacity: Math.max(0, (root.reveal - 0.5) * 2) * (pressed ? 0.7 : 1)
                tones: root.tones
                label: "Back"
                icon: "󰅁"; fallback: "‹"; size: 22
                onActivated: root.showGlobe(false, pointerActivation)
            }
            Text {
                x: 29 * root.reveal
                width: now.x - x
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
            PanelButton {
                id: now
                visible: root.preview >= 0
                width: visible ? implicitWidth : 0
                anchors.right: parent.right
                anchors.rightMargin: (origin.width + 4) * (1 - root.reveal)
                height: 32
                label: "Now"
                tones: root.tones
                labelColor: tones.accent
                backgroundColor: Qt.alpha(tones.accent, 0.12)
                onActivated: root.resetTime(pointerActivation)
                Keys.onEscapePressed: root.resetTime(false)
            }
            Item {
                id: origin
                anchors.right: parent.right
                width: 32; height: 32
                Component.onCompleted: root.globeOrigin = origin
                PanelIconButton {
                    visible: !!root.catalog && root.reveal === 0
                    enabled: !root.globe
                    scale: pressed && root.animate ? 0.97 : 1
                    tones: root.tones
                    label: "Globe"
                    icon: "󰇧"; fallback: "◎"
                    onActivated: root.showGlobe(true, pointerActivation)
                }
            }
        }
    }
    Text {
        id: loading
        visible: !root.catalog
        height: zones.running ? root.pendingRows * root.rowHeight + list.spacing + addCity.height : implicitHeight
        width: parent.width
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignHCenter
        text: zones.running ? "Loading cities…" : "Time zones unavailable"
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: 13
    }
    Column {
        id: list
        width: root.width
        spacing: 8
        visible: !root.searching && opacity > 0 && !!root.catalog
        enabled: !root.globe
        opacity: Math.max(0, 1 - root.reveal / 0.65)
        y: root.reveal * root.globeSize
        Item {
            width: parent.width
            height: root.order.length * root.rowHeight
            Repeater {
                id: rows
                model: root.order
                delegate: WorldCity { panel: root }
            }
        }
        Row {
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
    }
    Loader {
        id: mapView
        width: parent.width
        active: root.globe || root.reveal > 0
        visible: active && !root.searching
        enabled: root.globe
        opacity: Math.max(0, (root.reveal - 0.65) / 0.35)
        readonly property WorldGlobe view: item as WorldGlobe
        sourceComponent: WorldGlobe { panel: root }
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
            if (root.globe) mapView.view.select(zone, byPointer)
            else root.addCityId(zone)
            root.closeSearch(byPointer)
        }
    }
}

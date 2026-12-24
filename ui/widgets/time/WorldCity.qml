pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "WorldTime.js" as Time

FocusScope {
    id: row
    required property var panel
    required property string modelData
    required property int index
    readonly property var tones: panel.tones
    readonly property var city: panel.world.cities[modelData]
    readonly property string name: TimeZones.city(modelData)
    readonly property double reading: Time.wall(city, panel.instant)
    readonly property double day: Math.floor(reading / 1440) * 1440
    readonly property int minute: reading - day
    readonly property var light: Time.daylight(city, day)
    readonly property bool daylight: !!light && ((minute >= light.start && minute < light.end)
        || minute + 1440 < light.end || minute - 1440 >= light.start)
    readonly property bool dragging: panel.dragged === index
    readonly property bool movable: index >= panel.firstMovable && panel.order.length > panel.firstMovable + 1
    readonly property bool showActions: panel.dragged < 0 && (hover.hovered || activeFocus)
    readonly property string detail: {
        if (track.containsMouse && light && panel.preview < 0) {
            if (light.label) return light.label
            return "↑ " + Time.format(day + light.start, panel.twelve) + "   ↓ " + Time.format(day + light.end, panel.twelve)
        }
        if (index === 0) {
            const date = new Date(day * 60000).toISOString()
            return "Home · " + Qt.formatDateTime(date, "ddd, d MMM")
        }
        return Time.difference(reading, panel.homeTime)
    }
    width: panel.width
    height: panel.rowHeight
    z: dragging ? 1 : 0
    y: {
        if (dragging) return panel.dragY
        let slot = index
        if (panel.dragged >= 0) {
            if (index > panel.dragged && index <= panel.targetRow) slot--
            if (index < panel.dragged && index >= panel.targetRow) slot++
        }
        return slot * height
    }
    Behavior on y {
        enabled: row.panel.animate && row.panel.dragged >= 0 && !row.dragging
        NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
    }
    function focusTime() { track.forceActiveFocus() }

    Rectangle {
        anchors.fill: parent
        visible: row.dragging
        radius: 10
        color: row.tones.paper
        Rectangle { anchors.fill: parent; radius: 10; color: Qt.alpha(row.tones.accent, 0.12) }
    }
    HoverHandler { id: hover }
    MouseArea {
        id: grip
        width: parent.width; height: 45
        enabled: row.movable
        preventStealing: true
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        property real start
        onPressed: mouse => start = mouse.y
        onPositionChanged: mouse => {
            if (!pressed) return
            const delta = mouse.y - start
            if (!row.dragging && Math.abs(delta) < 5) return
            const p = row.panel
            p.dragY = Math.max(p.firstMovable * row.height, Math.min((p.order.length - 1) * row.height, row.y + delta))
            p.targetRow = Math.round(p.dragY / row.height)
            p.dragged = row.index
        }
        onReleased: if (row.dragging) row.panel.moveCity(row.index, row.panel.targetRow)
        onCanceled: row.panel.dragged = -1
    }
    component Label: Text {
        color: row.tones.ink
        font.family: row.tones.family
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    Label {
        y: 3
        width: Math.max(0, time.x - 8)
        text: row.name
        font.pixelSize: 15
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 12
        font.bold: !row.index
    }
    Label {
        id: time
        anchors.right: parent.right
        text: Time.format(row.reading, row.panel.twelve)
        font.pixelSize: row.width < 240 && row.panel.twelve ? 17 : 20
        font.bold: true
        color: row.index ? row.tones.ink : row.tones.accent
    }
    Label {
        y: 27
        width: row.showActions ? actions.x - 4 : parent.width
        text: row.detail
        font.pixelSize: 12
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 10
        color: row.tones.muted
    }
    Row {
        id: actions
        y: 22
        anchors.right: parent.right
        opacity: row.showActions ? 1 : 0
        Behavior on opacity {
            enabled: row.panel.animate && !row.activeFocus
            NumberAnimation { duration: 110; easing.type: Easing.OutCubic }
        }
        PanelIconButton {
            visible: row.index !== 0
            width: 26; height: 26
            tones: row.tones
            icon: "󰋜"; fallback: "⌂"; size: 15
            label: "Set " + row.name + " as home"
            onActivated: row.panel.pin(row.modelData)
        }
        PanelIconButton {
            visible: row.modelData !== row.panel.local
            width: 26; height: 26
            tones: row.tones
            icon: "󰅖"; fallback: "×"; size: 15
            label: "Remove " + row.name
            onActivated: row.panel.remove(row.modelData)
        }
    }
    MouseArea {
        id: track
        y: 46; height: 24; width: parent.width
        preventStealing: true
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        activeFocusOnTab: true
        Accessible.role: Accessible.Slider
        Accessible.name: row.name + " " + time.text
        property double startDay
        function scrub(x) {
            const m = Math.max(0, Math.min(1425, Math.round((x - rail.x) / rail.width * 96) * 15))
            row.panel.seek(Time.resolve(row.city, startDay + m, row.panel.instant))
        }
        onPressed: mouse => {
            row.panel.forceActiveFocus()
            startDay = row.day
            scrub(mouse.x)
        }
        onPositionChanged: mouse => { if (pressed) scrub(mouse.x) }
        Keys.onPressed: event => {
            if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                event.accepted = true
                row.panel.moveCity(row.index, row.index + (event.key === Qt.Key_Up ? -1 : 1), true)
            }
        }
        FocusRing { tones: row.tones }
        Rectangle {
            id: rail
            x: 7; width: parent.width - 14; height: 4
            anchors.verticalCenter: parent.verticalCenter
            radius: 2
            color: Qt.alpha(row.tones.ink, 0.14)
            readonly property color night: Style.seriesColor(row.tones.accent, [Style.warm])
            Repeater {
                model: row.light ? 3 : 0
                delegate: Rectangle {
                    required property int index
                    readonly property int shift: (index - 1) * 1440
                    x: Math.max(0, row.light.start + shift) / 1440 * rail.width
                    width: Math.max(0, Math.min(1440, row.light.end + shift) / 1440 * rail.width - x)
                    height: rail.height
                    radius: 2
                    color: Qt.alpha(Style.warm, 0.56)
                }
            }
            Rectangle {
                id: marker
                x: slide.value
                anchors.verticalCenter: parent.verticalCenter
                width: 14; height: 14; radius: 7
                color: row.daylight ? Style.warm : rail.night
                border.width: 2; border.color: row.tones.paper
                Rectangle {
                    visible: !!row.light && !row.daylight
                    x: 6; y: 1; width: 8; height: 8; radius: 4
                    color: row.tones.paper
                }
                ControlSlide {
                    id: slide
                    destination: row.minute / 1440 * rail.width - marker.width / 2
                    motionEnabled: row.tones.motionEnabled
                    shouldAnimate: () => row.panel.returning
                    duration: Style.collapseMs
                }
            }
        }
    }
}

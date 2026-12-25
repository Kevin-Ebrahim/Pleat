pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "WorldTime.js" as Time
import "Globe.js" as Globe

Column {
    id: root
    required property var panel
    readonly property var tones: panel.tones
    property string selected: panel.order.find(id => panel.cities[id].point) ?? ""
    property string hovered: ""
    readonly property var city: panel.cities[selected]
    readonly property var terrain: Globe.terrain()
    readonly property var locations: Globe.locations(panel.cities)
    property real latitude: 20
    property real longitude: 0
    Component.onCompleted: {
        if (selected) {
            latitude = panel.cities[selected].point[0]
            longitude = panel.cities[selected].point[1]
        }
    }
    readonly property var project: Globe.camera(latitude, longitude)
    readonly property real radius: disk.width / 2 - 10
    readonly property var points: Globe.pins(locations, project, radius)
    spacing: 10

    Connections {
        target: root.panel
        function onAnimateChanged() { if (!root.panel.animate) spin.complete() }
    }
    function turn(lat, lon, smooth) {
        spin.stop()
        hovered = ""
        const target = Math.max(-90, Math.min(90, lat))
        if (panel.animate && smooth) {
            tilt.to = target
            rotate.to = lon
            spin.start()
        } else {
            latitude = target
            longitude = lon
        }
    }
    function select(id, pointer) {
        const point = panel.cities[id].point
        if (!point) return
        const delta = point[1] - longitude
        turn(point[0], longitude + delta - 360 * Math.round(delta / 360), pointer)
        selected = id
    }
    ParallelAnimation {
        id: spin
        readonly property int turnMs: 260
        NumberAnimation { id: tilt; target: root; property: "latitude"; duration: spin.turnMs; easing.type: Easing.OutCubic }
        NumberAnimation { id: rotate; target: root; property: "longitude"; duration: spin.turnMs; easing.type: Easing.OutCubic }
    }
    Keys.onLeftPressed: turn(latitude, longitude - 10, false)
    Keys.onRightPressed: turn(latitude, longitude + 10, false)
    Keys.onUpPressed: turn(latitude + 10, longitude, false)
    Keys.onDownPressed: turn(latitude - 10, longitude, false)

    Item {
        id: dock
        anchors.horizontalCenter: parent.horizontalCenter
        width: root.panel.globeSize; height: width
    }
    // Fly above the scrolling viewport, then dock in its normal layout.
    // Keep the canvas at full resolution so only its transform changes.
    Canvas {
        id: disk
        readonly property real progress: root.panel.reveal
        visible: root.panel.globe || progress > 0
        parent: progress < 1 && root.panel.globeOrigin ? root.panel.globeOrigin : dock
        width: dock.width; height: width
        readonly property point center: {
            if (parent === dock) return Qt.point(width / 2, height / 2)
            const end = dock.mapToItem(parent, width / 2, height / 2)
            return Qt.point(parent.width / 2 * (1 - progress) + end.x * progress,
                            parent.height / 2 * (1 - progress) + end.y * progress)
        }
        x: center.x - width / 2
        y: center.y - height / 2
        scale: progress + (1 - progress) * 18 / Math.max(1, 2 * root.radius)
        enabled: root.panel.globe && progress === 1
        antialiasing: true
        readonly property double instant: root.panel.instant
        readonly property var pins: root.points
        readonly property var saved: root.panel.order
        readonly property var tones: root.tones
        onInstantChanged: requestPaint()
        onPinsChanged: requestPaint()
        onTonesChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        onPaint: Globe.draw(getContext("2d"), width, root.radius, tones, root.terrain, root.project,
                            instant, pins)

        // Hover changes the markers without repainting the terrain or daylight.
        Canvas {
            anchors.fill: parent
            antialiasing: true
            readonly property var pins: disk.pins
            readonly property var saved: disk.saved
            readonly property string selected: root.selected
            readonly property string hovered: root.hovered
            readonly property var tones: disk.tones
            onPinsChanged: requestPaint()
            onSavedChanged: requestPaint()
            onSelectedChanged: requestPaint()
            onHoveredChanged: requestPaint()
            onTonesChanged: requestPaint()
            onVisibleChanged: if (visible) requestPaint()
            onPaint: Globe.drawHighlights(getContext("2d"), width, tones, pins, saved, selected, hovered)
        }
        MouseArea {
            id: drag
            anchors.fill: parent
            hoverEnabled: true
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : root.hovered ? Qt.PointingHandCursor : Qt.OpenHandCursor
            property point last
            property point cursor
            property double stamp
            property real velocity
            property bool moved
            function nearest(mouse) {
                return Globe.nearest(disk.pins, mouse.x - width / 2, mouse.y - height / 2, disk.saved)
            }
            onEntered: cursor = mapToGlobal(mouseX, mouseY)
            onPressed: mouse => {
                spin.stop()
                root.forceActiveFocus()
                last = Qt.point(mouse.x, mouse.y)
                stamp = Date.now()
                moved = false
                velocity = 0
                root.hovered = ""
            }
            onPositionChanged: mouse => {
                if (!pressed) {
                    const pos = mapToGlobal(mouse.x, mouse.y)
                    if (!spin.running && Math.hypot(pos.x - cursor.x, pos.y - cursor.y) > 0.5)
                        root.hovered = nearest(mouse)
                    cursor = pos
                    return
                }
                const dx = mouse.x - last.x, dy = mouse.y - last.y
                if (!moved && Math.hypot(dx, dy) < 4) return
                moved = true
                const now = Date.now()
                const angle = -dx * 135 / width
                velocity = angle / Math.max(8, now - stamp)
                root.turn(root.latitude + dy * 135 / width, root.longitude + angle, false)
                last = Qt.point(mouse.x, mouse.y)
                stamp = now
            }
            onReleased: mouse => {
                cursor = mapToGlobal(mouse.x, mouse.y)
                if (!moved) {
                    const id = nearest(mouse)
                    if (id) root.select(id, true)
                } else if (Date.now() - stamp < 80) {
                    root.turn(root.latitude, root.longitude + Math.max(-40, Math.min(40, velocity * 80)), true)
                }
            }
            onExited: root.hovered = ""
            onWheel: wheel => {
                root.turn(root.latitude, root.longitude - (wheel.angleDelta.y || wheel.angleDelta.x) / 10, false)
            }
        }
        Rectangle {
            readonly property var pin: root.hovered ? disk.pins.find(p => p.id === root.hovered) : null
            readonly property real centerY: disk.height / 2 + (pin?.y ?? 0)
            visible: !!pin && root.hovered !== root.selected
            width: Math.min(disk.width, tip.implicitWidth + 16)
            height: 26
            x: Math.max(0, Math.min(disk.width - width, (disk.width - width) / 2 + (pin?.x ?? 0)))
            y: centerY < height + 15 ? centerY + 15 : centerY - height - 15
            radius: 7
            color: root.tones.paper
            border.color: root.tones.line
            Text {
                id: tip
                anchors.centerIn: parent
                width: parent.width - 16
                text: !root.hovered ? "" : TimeZones.city(root.hovered) + "  "
                    + Time.format(Time.wall(root.panel.cities[root.hovered], disk.instant), root.panel.twelve)
                font.family: root.tones.family
                font.pixelSize: 12
                elide: Text.ElideMiddle
                color: root.tones.ink
            }
        }
    }
    Item {
        width: parent.width; height: 44
        Text {
            width: Math.max(0, reading.x - 8)
            text: root.selected ? TimeZones.city(root.selected) : "Choose a city"
            font.family: root.tones.family
            font.pixelSize: 16
            font.bold: true
            color: root.tones.ink
            elide: Text.ElideRight
        }
        Text {
            id: reading
            anchors.right: parent.right
            text: root.city ? Time.format(Time.wall(root.city, root.panel.instant), root.panel.twelve) : ""
            font.family: root.tones.family
            font.pixelSize: 19
            color: root.tones.accent
        }
        Text {
            width: parent.width; y: 25
            text: root.city ? root.city.country + " · " + Time.utc(Time.offset(root.city, root.panel.instant))
                : "Drag to rotate"
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.tones.muted
            elide: Text.ElideRight
        }
    }
    Row {
        width: parent.width
        enabled: root.panel.reveal > 0.65
        spacing: 8
        PanelButton {
            width: parent.width - (save.visible ? save.width + 8 : 0)
            height: 34
            label: "Jump to city"
            tones: root.tones
            secondary: true
            onActivated: root.panel.openSearch()
        }
        PanelButton {
            id: save
            visible: !!root.selected && !root.panel.order.includes(root.selected)
            height: 34
            label: "+ Add city"
            tones: root.tones
            labelColor: tones.accent
            backgroundColor: Qt.alpha(tones.accent, 0.12)
            onActivated: root.panel.world.add(root.selected)
        }
    }
}

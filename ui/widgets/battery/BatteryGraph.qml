pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Rectangle {
    id: root
    required property var tones
    required property color accent
    required property var info
    required property var samples
    required property real now
    required property bool loading
    property int hours: 1
    readonly property real span: hours * 3600
    readonly property var points: samples.filter(p => p[0] >= now - span && p[0] <= now)
    readonly property real peak: Math.max(5, Math.ceil(Math.max(...points.map(p => p[1])) / 5) * 5)
    property int cursor: -1
    readonly property var sample: points[cursor]
    readonly property bool mixed: points.some(p => p[2] === 1) && points.some(p => p[2] === 2)
    height: 172
    radius: 13
    color: Qt.tint(tones.paper, Qt.alpha(tones.ink, 0.065))
    onPointsChanged: {
        cursor = -1
        graph.requestPaint()
    }
    onAccentChanged: graph.requestPaint()

    function time(seconds) {
        return Qt.formatTime(new Date(seconds * 1000), "HH:mm")
    }
    function xPos(point) {
        return (1 - (now - point[0]) / span) * graph.width
    }
    function yPos(point) {
        return graph.height - 3 - point[1] / peak * (graph.height - 6)
    }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 11
        color: root.tones.muted
    }
    Label {
        x: 13; y: 14
        font.pixelSize: 12
        text: root.mixed ? "Battery power" : root.info.discharging ? "Power draw"
            : root.info.charging ? "Charging power" : "Battery power"
    }
    Row {
        anchors.right: parent.right
        anchors.rightMargin: 9
        y: 7
        spacing: 2
        Repeater {
            model: [1, 6]
            delegate: MouseArea {
                id: range
                required property int modelData
                width: 32; height: 30
                activeFocusOnTab: true
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData === 1 ? "Last hour" : "Last six hours"
                Accessible.checked: root.hours === modelData
                Accessible.onPressAction: root.hours = modelData
                onClicked: root.hours = modelData
                Keys.onReturnPressed: root.hours = modelData
                Keys.onEnterPressed: root.hours = modelData
                Keys.onSpacePressed: root.hours = modelData
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: 23; radius: 6
                    color: range.modelData === root.hours ? Qt.alpha(root.tones.ink, 0.1)
                         : range.containsMouse ? Qt.alpha(root.tones.ink, 0.06) : "transparent"
                }
                Label {
                    anchors.centerIn: parent
                    text: range.modelData + "h"
                    color: range.modelData === root.hours ? root.tones.ink : root.tones.muted
                    opacity: range.pressed ? 0.7 : 1
                }
                FocusRing { tones: root.tones }
            }
        }
    }
    Row {
        x: 13; y: 36
        spacing: 8
        Label {
            id: reading
            font.pixelSize: 18
            font.bold: true
            color: root.tones.ink
            text: (root.sample ? root.sample[1] : root.info.watts).toFixed(1) + " W"
        }
        Label {
            id: stamp
            anchors.baseline: reading.baseline
            text: !root.sample ? "Now" : root.time(root.sample[0])
                + (root.sample[2] === 1 ? " in" : root.sample[2] === 2 ? " out" : "")
        }
    }
    Canvas {
        id: graph
        x: 13; y: 68; width: parent.width - 26; height: 70
        visible: root.points.length > 1
        onVisibleChanged: if (visible) requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.fillStyle = Qt.alpha(root.tones.ink, 0.1)
            for (let y of [3, height / 2, height - 3])
                for (let x = 0; x < width; x += 6) ctx.fillRect(x, y, 3, 1)

            const fill = ctx.createLinearGradient(0, 0, 0, height)
            fill.addColorStop(0, Qt.alpha(root.accent, 0.32))
            fill.addColorStop(1, Qt.alpha(root.accent, 0.02))
            ctx.strokeStyle = root.accent
            ctx.fillStyle = fill
            ctx.lineWidth = 1.6
            ctx.lineJoin = "round"
            // Leave breaks in the trace when the machine was asleep.
            const points = root.points
            for (let i = 0; i < points.length; ++i) {
                const first = root.xPos(points[i])
                ctx.beginPath()
                ctx.moveTo(first, root.yPos(points[i]))
                while (i + 1 < points.length && points[i + 1][0] - points[i][0] <= 600) {
                    ++i
                    ctx.lineTo(root.xPos(points[i]), root.yPos(points[i]))
                }
                ctx.stroke()
                ctx.lineTo(root.xPos(points[i]), height)
                ctx.lineTo(first, height)
                ctx.fill()
            }
        }
    }
    Label {
        anchors.centerIn: graph
        visible: !graph.visible
        text: root.loading ? "Loading history…" : "No history available"
    }
    Rectangle {
        visible: graph.visible
        readonly property var point: root.sample ?? root.points[root.points.length - 1]
        x: graph.x + (point ? root.xPos(point) : 0) - width / 2
        y: graph.y + (point ? root.yPos(point) : 0) - height / 2
        width: 7; height: 7; radius: 4
        color: root.accent
        border.color: root.color
    }
    MouseArea {
        anchors.fill: graph
        enabled: graph.visible
        hoverEnabled: true
        cursorShape: Qt.CrossCursor
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Slider
        Accessible.name: "Power history"
        Accessible.description: reading.text + " " + stamp.text
        Accessible.onDecreaseAction: step(-1)
        Accessible.onIncreaseAction: step(1)
        Keys.onLeftPressed: step(-1)
        Keys.onRightPressed: step(1)
        onActiveFocusChanged: if (!activeFocus) root.cursor = -1
        function step(delta) {
            const last = root.points.length - 1
            root.cursor = Math.max(0, Math.min(last, (root.cursor < 0 ? last : root.cursor) + delta))
        }
        function inspect(x) {
            const t = root.now - (1 - x / width) * root.span
            let i = 0
            while (i + 1 < root.points.length && (root.points[i][0] + root.points[i+1][0]) / 2 < t) ++i
            root.cursor = i
        }
        onPressed: mouse => inspect(mouse.x)
        onPositionChanged: mouse => inspect(mouse.x)
        onExited: root.cursor = -1
        FocusRing { tones: root.tones; anchors.margins: -5 }
    }
    Label { x: 13; y: 145; text: root.time(root.now - root.span) }
    Label { anchors.horizontalCenter: parent.horizontalCenter; y: 145; text: root.time(root.now - root.span / 2) }
    Label { anchors.right: graph.right; y: 145; text: "Now" }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Rectangle {
    id: root
    required property var tones
    required property color accent
    required property int percent
    required property var samples
    required property real now
    property Trace trace: longTrace
    readonly property real span: trace.span
    readonly property int hours: span / 3600
    readonly property var points: trace.points
    property real blend: 1
    property int cursor: -1
    readonly property var sample: points[cursor]
    readonly property int maxGap: 600
    readonly property bool hasRecent: shortTrace.points.length > 1
    visible: longTrace.points.length > 1
    onHasRecentChanged: if (!hasRecent) selectRange(24)
    height: 172
    radius: 13
    color: Qt.tint(tones.paper, Qt.alpha(tones.ink, 0.065))
    onPointsChanged: cursor = -1

    function selectRange(value, pointer = false) {
        if (value === 6 && !hasRecent) return
        if (value === hours && (pointer || !fade.running)) return
        fade.stop()
        trace = value === 24 ? longTrace : shortTrace
        if (pointer && tones.motionEnabled) fade.start()
        else blend = Number(hours === 24)
    }

    NumberAnimation {
        id: fade
        target: root; property: "blend"; to: Number(root.hours === 24)
        duration: Style.reduced ? Style.feedbackMs : Style.navigationMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }

    function time(seconds) {
        return Qt.formatTime(new Date(seconds * 1000), "HH:mm")
    }
    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 11
        color: root.tones.muted
    }
    Label {
        x: 13; y: 14
        font.pixelSize: 12
        text: "Battery level"
    }
    Rectangle {
        id: indicator
        x: ranges.x
        y: ranges.y + (ranges.height - height) / 2
        width: 32; height: 23; radius: 6
        color: Qt.alpha(root.tones.ink, 0.1)
        transform: Translate {
            x: (ranges.width - indicator.width) * (Style.reduced ? Number(root.hours === 24) : root.blend)
        }
    }
    Row {
        id: ranges
        anchors.right: parent.right
        anchors.rightMargin: 9
        y: 7
        spacing: 2
        Repeater {
            model: [6, 24]
            delegate: MouseArea {
                id: range
                required property int modelData
                width: indicator.width; height: 30
                enabled: modelData === 24 || root.hasRecent
                opacity: enabled ? 1 : 0.45
                activeFocusOnTab: enabled
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData === 6 ? "Last six hours" : "Last 24 hours"
                Accessible.checked: root.hours === modelData
                Accessible.onPressAction: root.selectRange(modelData)
                onClicked: root.selectRange(modelData, true)
                Keys.onReturnPressed: root.selectRange(modelData)
                Keys.onEnterPressed: root.selectRange(modelData)
                Keys.onSpacePressed: root.selectRange(modelData)
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: 23; radius: 6
                    color: range.containsMouse && range.modelData !== root.hours
                         ? Qt.alpha(root.tones.ink, 0.06) : "transparent"
                    HoverFade on color { enabled: root.tones.motionEnabled && !range.activeFocus }
                }
                Label {
                    anchors.centerIn: parent
                    text: range.modelData + "h"
                    color: range.modelData === root.hours ? root.tones.ink : root.tones.muted
                }
                FocusRing { tones: root.tones }
            }
        }
    }
    TextMetrics {
        id: readingSize
        font: reading.font
        text: "100%"
    }
    Row {
        x: 13; y: 36
        spacing: 8
        Label {
            id: reading
            width: Math.max(implicitWidth, Math.ceil(readingSize.advanceWidth))
            font.pixelSize: 18
            font.bold: true
            color: root.tones.ink
            text: (root.sample ? Math.round(root.sample[1]) : root.percent) + "%"
        }
        Label {
            id: stamp
            anchors.baseline: reading.baseline
            text: !root.sample ? "Now" : root.time(root.sample[0])
                + (root.sample[2] === 1 ? " · Charging" : "")
        }
    }
    // Scrubbing and blending use the painted traces without redrawing the lines.
    component Trace: Canvas {
        id: plot
        required property real span
        readonly property var points: root.samples.filter(p => p[0] >= root.now - span && p[0] <= root.now)
        readonly property color accent: root.accent
        anchors.fill: parent
        visible: points.length > 1 && opacity > 0
        function xPos(point) {
            return (1 - (root.now - point[0]) / span) * width
        }
        function yPos(point) {
            return height - 3 - point[1] / 100 * (height - 6)
        }
        onPointsChanged: if (visible) requestPaint()
        onAccentChanged: if (visible) requestPaint()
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
            ctx.lineWidth = 1.6
            ctx.lineJoin = "round"
            // Leave breaks in the trace when the machine was asleep.
            for (let i = 0; i < points.length; ++i) {
                const first = xPos(points[i])
                const start = i
                ctx.beginPath()
                ctx.moveTo(first, yPos(points[i]))
                while (i + 1 < points.length && points[i + 1][0] - points[i][0] <= root.maxGap) {
                    ++i
                    ctx.lineTo(xPos(points[i]), yPos(points[i]))
                }
                if (i === start) {
                    ctx.fillStyle = root.accent
                    ctx.fillRect(first - 1, yPos(points[i]) - 1, 2, 2)
                    continue
                }
                ctx.stroke()
                ctx.fillStyle = fill
                ctx.lineTo(xPos(points[i]), height)
                ctx.lineTo(first, height)
                ctx.fill()

                // Shade only intervals bounded by charging samples.
                for (let j = start; j < i; ++j) {
                    if (points[j][2] !== 1) continue
                    const left = xPos(points[j])
                    while (j < i && points[j + 1][2] === 1) ++j
                    const spanWidth = xPos(points[j]) - left
                    if (!spanWidth) continue
                    ctx.fillStyle = Qt.alpha(root.accent, 0.10)
                    ctx.fillRect(left, 0, spanWidth, height)
                    ctx.fillStyle = root.accent
                    ctx.fillRect(left, height - 2, spanWidth, 2)
                }
            }
        }
        Rectangle {
            readonly property var point: (root.trace === plot && root.sample) || plot.points[plot.points.length - 1]
            visible: !!point && (root.trace === plot && !!root.sample || root.now - point[0] <= root.maxGap)
            x: (point ? plot.xPos(point) : 0) - width / 2
            y: (point ? plot.yPos(point) : 0) - height / 2
            width: 7; height: 7; radius: 4
            color: plot.accent
            border.color: root.color
        }
    }
    Item {
        id: graph
        x: 13; y: 68; width: parent.width - 26; height: 70
        Trace { id: shortTrace; span: 21600; opacity: 1 - root.blend }
        Trace { id: longTrace; span: 86400; opacity: root.blend }
    }
    MouseArea {
        anchors.fill: graph
        enabled: root.points.length > 1
        hoverEnabled: true
        cursorShape: Qt.CrossCursor
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Slider
        Accessible.name: "Battery level history"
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
    Label { x: 13; y: 145; text: root.hours + "h ago" }
    Label { anchors.horizontalCenter: parent.horizontalCenter; y: 145; text: root.hours / 2 + "h ago" }
    Label { anchors.right: graph.right; y: 145; text: "Now" }
}

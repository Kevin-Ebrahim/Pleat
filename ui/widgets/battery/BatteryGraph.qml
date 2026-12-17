pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Rectangle {
    id: root
    required property var tones
    required property color accent
    property bool loading: false
    property bool available: true
    required property int percent
    required property var samples
    required property real now
    readonly property var traces: [shortTrace, dayTrace, weekTrace]
    // Follow the available history until the user picks a range.
    property int selectedIndex: dayTrace.points.length < 2 && weekTrace.points.length > 1 ? 2 : 1
    readonly property Trace trace: traces[selectedIndex]
    readonly property real span: trace.span
    readonly property int hours: span / 3600
    readonly property var points: trace.points
    property real blend: 1
    property real previousIndex: 1
    property int cursor: -1
    readonly property var sample: points[cursor]
    readonly property int maxGap: 600
    height: 172
    radius: 13
    color: Qt.tint(tones.paper, Qt.alpha(tones.ink, 0.065))
    onPointsChanged: cursor = -1

    function selectRange(value, pointer = false) {
        const index = traces.findIndex(t => t.span === value * 3600)
        if (index < 0) return
        const animate = pointer && tones.motionEnabled && index !== selectedIndex
        fade.stop()
        if (animate) {
            previousIndex = indicator.position
            for (const plot of traces) plot.previousOpacity = plot.opacity
        }
        selectedIndex = index
        blend = animate ? 0 : 1
        if (animate) fade.start()
    }

    NumberAnimation {
        id: fade
        target: root; property: "blend"; to: 1
        duration: Style.reduced ? Style.feedbackMs : Style.navigationMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }

    function time(seconds) {
        const date = new Date(seconds * 1000)
        return (hours === 168 ? Qt.formatDate(date, "ddd") + " " : "") + Qt.formatTime(date, "HH:mm")
    }
    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 11
        color: root.tones.muted
    }
    Label {
        x: 13; y: 14
        width: ranges.x - x - 3
        font.pixelSize: 12
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 10
        text: "Battery level"
    }
    Rectangle {
        id: indicator
        opacity: ranges.opacity
        x: ranges.x
        y: ranges.y + (ranges.height - height) / 2
        readonly property real position: Style.reduced ? root.selectedIndex
            : root.previousIndex * (1 - root.blend) + root.selectedIndex * root.blend
        width: root.width < 220 ? 28 : 32
        height: 23; radius: 6
        color: Qt.alpha(root.tones.ink, 0.1)
        transform: Translate {
            x: indicator.position * (indicator.width + ranges.spacing)
        }
    }
    Row {
        id: ranges
        opacity: root.available ? 1 : 0.45
        anchors.right: parent.right
        anchors.rightMargin: 9
        y: 7
        spacing: 2
        Repeater {
            model: [6, 24, 168]
            delegate: MouseArea {
                id: range
                enabled: root.available
                required property int modelData
                width: indicator.width; height: 30
                activeFocusOnTab: enabled
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.RadioButton
                Accessible.name: modelData === 168 ? "Last seven days" : "Last " + modelData + " hours"
                Accessible.checked: root.hours === modelData
                Accessible.onPressAction: root.selectRange(modelData)
                onClicked: root.selectRange(modelData, true)
                Keys.onReturnPressed: root.selectRange(modelData)
                Keys.onEnterPressed: root.selectRange(modelData)
                Keys.onSpacePressed: root.selectRange(modelData)
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width; height: indicator.height; radius: indicator.radius
                    color: colorFade.value
                    ColorFade {
                        id: colorFade
                        motionEnabled: root.tones.motionEnabled && !range.activeFocus
                        target: range.containsMouse && range.modelData !== root.hours
                             ? Qt.alpha(root.tones.ink, 0.06) : "transparent"
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: parent.radius
                        visible: range.pressed && range.containsMouse
                        color: Qt.alpha(root.tones.ink, 0.14)
                    }
                }
                Label {
                    anchors.centerIn: parent
                    text: range.modelData === 168 ? "7d" : range.modelData + "h"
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
            font.pixelSize: root.hours === 168 && root.width < 220 ? 10 : 11
            text: !root.sample ? "Now" : root.time(root.sample[0])
                + (root.sample[2] === 1 ? " · Charging" : "")
        }
    }
    // Scrubbing and blending use the painted traces without redrawing the lines.
    component Trace: Canvas {
        id: plot
        required property real span
        property real previousOpacity: 0
        opacity: previousOpacity * (1 - root.blend) + Number(root.trace === plot) * root.blend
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
        Trace { id: shortTrace; span: 21600 }
        Trace { id: dayTrace; span: 86400 }
        Trace { id: weekTrace; span: 604800 }
        Label {
            anchors.centerIn: parent
            visible: root.points.length < 2
            opacity: root.trace.opacity
            text: root.loading ? "Loading history…" : !root.available ? "History unavailable"
                : root.points.length ? "Only one reading" : "No readings in this range"
        }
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
            // BatteryDetails orders samples by time. Equal midpoints belong to the earlier reading.
            const points = root.points
            let low = 0
            let high = points.length - 1
            while (low < high) {
                const mid = Math.floor((low + high) / 2)
                if ((points[mid][0] + points[mid + 1][0]) / 2 < t) low = mid + 1
                else high = mid
            }
            root.cursor = low
        }
        onPressed: mouse => inspect(mouse.x)
        onPositionChanged: mouse => inspect(mouse.x)
        onExited: root.cursor = -1
        FocusRing { tones: root.tones; anchors.margins: -5 }
    }
    Label { x: 13; y: 145; text: root.hours === 168 ? "7d ago" : root.hours + "h ago" }
    Label { anchors.horizontalCenter: parent.horizontalCenter; y: 145; text: root.hours === 168 ? "3½d ago" : root.hours / 2 + "h ago" }
    Label { anchors.right: graph.right; y: 145; text: "Now" }
}

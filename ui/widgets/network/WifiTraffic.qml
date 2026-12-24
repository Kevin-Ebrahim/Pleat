pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."

Rectangle {
    id: root
    required property var tones
    required property string iface
    readonly property bool narrow: width < 264
    height: narrow ? 151 : 136
    radius: 13
    color: Qt.alpha(tones.ink, 0.065)

    property var previous: null
    property var samples: []
    readonly property bool sampling: visible && enabled && !!iface
    onSamplingChanged: reset()
    onIfaceChanged: reset()
    function reset() {
        previous = null
        samples = []
    }
    function sample(data, now) {
        const row = data.split("\n").find(line => line.trim().startsWith(iface + ":"))
        if (!row) {
            reset()
            return
        }
        const fields = row.slice(row.lastIndexOf(":") + 1).trim().split(/\s+/)
        const down = Number(fields[0]), up = Number(fields[8])
        if (!Number.isFinite(down) || !Number.isFinite(up)) return
        if (previous && now > previous.time && down >= previous.down && up >= previous.up) {
            const seconds = (now - previous.time) / 1000
            samples = [...samples.slice(-29), {down: (down - previous.down) / seconds,
                                               up: (up - previous.up) / seconds}]
        } else samples = []
        previous = {time: now, down, up}
    }
    FileView {
        id: counters
        path: root.sampling ? "/proc/net/dev" : ""
        onLoaded: if (root.sampling) root.sample(text(), Date.now())
        onLoadFailed: root.reset()
    }
    Timer {
        interval: 1000
        running: root.sampling
        repeat: true
        onTriggered: counters.reload()
    }

    component Rate: Item {
        id: rate
        required property bool upload
        readonly property color accent: upload ? Style.seriesColor(Style.palette.green, [root.tones.accent]) : root.tones.accent
        readonly property var readings: root.samples.map(point => upload ? point.up : point.down)
        readonly property real peak: Math.max(0, ...readings)
        function format(value) {
            let unit = 0
            while (unit < 3 && Number(value.toFixed(unit ? 1 : 0)) >= 1024) { value /= 1024; ++unit }
            return value.toFixed(unit ? 1 : 0) + [" B/s", " KiB/s", " MiB/s", " GiB/s"][unit]
        }
        width: root.width / 2 - 26
        y: 11
        height: root.height - 2 * y
        Glyph {
            y: 4
            icon: rate.upload ? "󰁝" : "󰁅"
            fallback: rate.upload ? "↑" : "↓"
            family: root.tones.family
            tint: rate.accent
            size: 15
        }
        Text {
            x: 21; height: 24
            verticalAlignment: Text.AlignVCenter
            text: rate.upload ? "Upload" : "Download"
            color: root.tones.muted
            font.family: root.tones.family
            font.pixelSize: root.width < 260 ? 11 : 12
        }
        Text {
            y: 26; height: 24; width: parent.width
            verticalAlignment: Text.AlignVCenter
            text: rate.readings.length ? rate.format(rate.readings[rate.readings.length - 1]) : "—"
            color: root.tones.ink
            font.family: root.tones.family
            font.pixelSize: 16
            font.bold: true
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
        }
        Text {
            y: 98; width: parent.width
            text: "Peak" + (root.narrow ? "\n" : " ") + (rate.readings.length ? rate.format(rate.peak) : "—")
            color: root.tones.muted
            font.family: root.tones.family
            font.pixelSize: 11
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 9
        }
        onReadingsChanged: chart.requestPaint()
        onAccentChanged: chart.requestPaint()
        Canvas {
            id: chart
            y: 55; height: 37; width: parent.width
            readonly property real ceiling: Math.max(1024, rate.peak)
            function xAt(i) { return i * width / Math.max(1, rate.readings.length - 1) }
            function yAt(value) { return height - 2 - (height - 5) * value / ceiling }
            Rectangle {
                visible: rate.peak > 0 && rate.readings.length > 1
                width: 6; height: 6; radius: 3
                x: chart.xAt(rate.readings.lastIndexOf(rate.peak)) - radius
                y: chart.yAt(rate.peak) - radius
                color: rate.accent
            }
            onPaint: {
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                const values = rate.readings
                if (values.length < 2) return
                const fill = ctx.createLinearGradient(0, 0, 0, height)
                fill.addColorStop(0, Qt.alpha(rate.accent, 0.29))
                fill.addColorStop(1, Qt.alpha(rate.accent, 0.01))
                ctx.beginPath()
                for (let i = 0; i < values.length; ++i) {
                    const x = xAt(i)
                    const y = yAt(values[i])
                    if (i === 0) ctx.moveTo(0, y)
                    else ctx.lineTo(x, y)
                }
                ctx.lineJoin = "round"
                ctx.strokeStyle = rate.accent
                ctx.lineWidth = 1.55
                ctx.stroke()
                ctx.lineTo(width, height)
                ctx.lineTo(0, height)
                ctx.fillStyle = fill
                ctx.fill()
            }
        }
    }
    Rate { x: 13; upload: false }
    Rectangle { x: parent.width / 2; y: 16; width: 1; height: parent.height - 32; color: Qt.alpha(root.tones.ink, 0.09) }
    Rate { x: parent.width / 2 + 13; upload: true }
}

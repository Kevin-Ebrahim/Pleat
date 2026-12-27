import QtQuick

Canvas {
    required property var tones
    required property color accent
    required property real span
    required property real now
    required property real maxGap
    required property var points
    // Ordered from the lowest upper bound to the highest.
    property var bands: []
    function colorAt(value) {
        return bands.find(band => value <= band.max)?.color ?? accent
    }
    function stroke(ctx) {
        if (!bands.length) return accent
        const gradient = ctx.createLinearGradient(0, yPos([0, 0]), 0, yPos([0, 100]))
        for (const band of bands) {
            gradient.addColorStop(band.max / 100, band.color)
            gradient.addColorStop((band.max + 0.1) / 100, colorAt(band.max + 0.1))
        }
        return gradient
    }
    function xPos(point) {
        return (1 - (now - point[0]) / span) * width
    }
    function yPos(point) {
        return height - 3 - point[1] / 100 * (height - 6)
    }
    // Reuse the canvas when returning to an unchanged history range.
    readonly property color gridColor: Qt.alpha(tones.ink, 0.1)
    property bool dirty: true
    function invalidate() {
        dirty = true
        if (visible) requestPaint()
    }
    onWidthChanged: invalidate()
    onHeightChanged: invalidate()
    onGridColorChanged: invalidate()
    onSpanChanged: invalidate()
    onNowChanged: invalidate()
    onMaxGapChanged: invalidate()
    onPointsChanged: invalidate()
    onAccentChanged: invalidate()
    onBandsChanged: invalidate()
    onVisibleChanged: if (visible && dirty) requestPaint()
    onPaint: {
        dirty = false
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.fillStyle = gridColor
        for (let y of [3, height / 2, height - 3])
            for (let x = 0; x < width; x += 6) ctx.fillRect(x, y, 3, 1)

        const fill = ctx.createLinearGradient(0, 0, 0, height)
        fill.addColorStop(0, Qt.alpha(accent, 0.32))
        fill.addColorStop(1, Qt.alpha(accent, 0.02))
        ctx.strokeStyle = stroke(ctx)
        ctx.lineWidth = 1.6
        ctx.lineJoin = "round"
        // Leave breaks in the trace when the machine was asleep.
        for (let i = 0; i < points.length; ++i) {
            const first = xPos(points[i])
            const start = i
            ctx.beginPath()
            ctx.moveTo(first, yPos(points[i]))
            while (i + 1 < points.length && points[i + 1][0] - points[i][0] <= maxGap) {
                ++i
                ctx.lineTo(xPos(points[i]), yPos(points[i]))
            }
            if (i === start) {
                ctx.fillStyle = colorAt(points[i][1])
                ctx.fillRect(first - 1, yPos(points[i]) - 1, 2, 2)
                continue
            }
            ctx.stroke()
            ctx.fillStyle = fill
            ctx.lineTo(xPos(points[i]), height)
            ctx.lineTo(first, height)
            ctx.fill()

            // A third value of 1 at both ends highlights an interval.
            for (let j = start; j < i; ++j) {
                if (points[j][2] !== 1) continue
                const left = xPos(points[j])
                while (j < i && points[j + 1][2] === 1) ++j
                const spanWidth = xPos(points[j]) - left
                if (!spanWidth) continue
                ctx.fillStyle = Qt.alpha(accent, 0.10)
                ctx.fillRect(left, 0, spanWidth, height)
                ctx.fillStyle = accent
                ctx.fillRect(left, height - 2, spanWidth, 2)
            }
        }
    }
}

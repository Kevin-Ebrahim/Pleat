import QtQuick

Canvas {
    id: dial
    required property color accent
    required property color track
    required property var percent
    property bool small: false
    width: small ? 21 : 66
    height: small ? 20 : 58
    onPercentChanged: requestPaint()
    onTrackChanged: requestPaint()
    onAccentChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.lineWidth = small ? 2.6 : 5
        ctx.lineCap = "round"
        function arc(value, color) {
            ctx.beginPath()
            ctx.strokeStyle = color
            ctx.arc(width / 2, width / 2, width * 0.425, Math.PI * .75, Math.PI * (.75 + 1.5 * value / 100))
            ctx.stroke()
        }
        arc(100, track)
        if (Number.isFinite(percent)) arc(percent, accent)
        else if (small) {
            ctx.fillStyle = accent
            ctx.fillRect(width * .35, width / 2 - 1, width * .3, 2)
        }
    }
}

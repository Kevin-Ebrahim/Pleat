import QtQuick

Canvas {
    width: 12; height: 12
    opacity: 0
    property color tint: "transparent"
    property string loaded: ""
    required property string cover
    required property size sourceSize
    onAvailableChanged: if (available) updateCover()
    onCoverChanged: if (available) updateCover()
    function updateCover() {
        if (loaded) unloadImage(loaded)
        tint = "transparent"
        loaded = cover
        if (cover) {
            loadImage(cover, sourceSize)
            requestPaint()
        }
    }
    onImageLoaded: requestPaint()
    onPaint: {
        if (!cover || !isImageLoaded(cover)) return
        const ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        ctx.drawImage(cover, 0, 0, width, height)
        const pixels = ctx.getImageData(0, 0, width, height).data
        let r = 0, g = 0, b = 0, alpha = 0
        for (let i = 0; i < pixels.length; i += 4) {
            r += pixels[i]
            g += pixels[i + 1]
            b += pixels[i + 2]
            alpha += pixels[i + 3]
        }
        if (!alpha) { tint = "transparent"; return }
        // Limit brightness without amplifying noise on nearly black covers.
        const gain = 0.8 / Math.max(64 * width * height, r, g, b)
        tint = Qt.rgba(r * gain, g * gain, b * gain, 1)
    }
}

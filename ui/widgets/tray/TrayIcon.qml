pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    property alias source: image.source
    readonly property bool available: image.status === Image.Ready && probe.valid

    readonly property bool missing: image.status === Image.Null || image.status === Image.Error
        || (image.status === Image.Ready && probe.checked && !probe.valid)

    Image {
        id: image
        anchors.fill: parent
        visible: root.available
        sourceSize: Qt.size(width, height)
        fillMode: Image.PreserveAspectFit
        onSourceChanged: probe.load()
    }

    // Quickshell reports missing icons as ready pixmaps. Sample the four
    // quadrants of its black/magenta placeholder once per source.
    Canvas {
        id: probe
        width: 16; height: 16
        opacity: 0
        property bool valid: false
        property bool checked: false
        property url pending
        function load() {
            checked = false
            valid = false
            if (!available) return
            if (pending.toString()) unloadImage(pending)
            pending = root.source
            if (!pending.toString()) return
            loadImage(pending, image.sourceSize)
            requestPaint()
        }
        onAvailableChanged: load()
        onImageLoaded: requestPaint()
        onPaint: {
            if (!pending.toString() || !isImageLoaded(pending)) return
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            // Wayland's window scale can be fractional even when Screen reports an integer.
            const ratio = Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
            ctx.save()
            ctx.scale(1 / ratio, 1 / ratio)
            ctx.drawImage(pending, 0, 0, width, height)
            ctx.restore()
            const pixels = ctx.getImageData(0, 0, width, height).data
            const black = i => !pixels[i] && !pixels[i + 1] && !pixels[i + 2] && pixels[i + 3] === 255
            const magenta = i => pixels[i] >= 210 && !pixels[i + 1] && pixels[i + 2] >= 210 && pixels[i + 3] === 255
            const sample = (x, y) => 4 * (y * width + x)
            const missing = black(sample(4, 4)) && magenta(sample(12, 4))
                && magenta(sample(4, 12)) && black(sample(12, 12))
            // A transparent pixmap is also a missing icon, even when it decoded.
            for (let i = 3; !missing && i < pixels.length; i += 4) {
                if (pixels[i]) { valid = true; break }
            }
            unloadImage(pending)
            pending = ""
            checked = true
        }
    }
}

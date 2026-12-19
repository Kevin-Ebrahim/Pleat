pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    property alias source: image.source
    readonly property bool available: image.status === Image.Ready && probe.valid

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
        width: 2; height: 2
        opacity: 0
        property bool valid: false
        property url pending
        function load() {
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
            ctx.clearRect(0, 0, 2, 2)
            // Wayland's window scale can be fractional even when Screen reports an integer.
            const ratio = Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
            ctx.save()
            ctx.scale(1 / ratio, 1 / ratio)
            ctx.drawImage(pending, 0, 0, 2, 2)
            ctx.restore()
            const pixels = ctx.getImageData(0, 0, 2, 2).data
            const black = i => !pixels[i] && !pixels[i + 1] && !pixels[i + 2] && pixels[i + 3] === 255
            const magenta = i => pixels[i] >= 210 && !pixels[i + 1] && pixels[i + 2] >= 210 && pixels[i + 3] === 255
            valid = !(black(0) && magenta(4) && magenta(8) && black(12))
            unloadImage(pending)
            pending = ""
        }
    }
}

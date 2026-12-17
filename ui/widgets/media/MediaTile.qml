pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import "../.."

Item {
    id: root
    required property MediaState media
    property bool showIcon: true
    readonly property real radius: width * 0.15
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    property bool animate: true
    property string artwork: media?.artUrl ?? ""
    readonly property alias image: cover
    height: width

    Loader {
        anchors.centerIn: parent
        active: root.showIcon && cover.opacity < 1
        sourceComponent: Glyph {
            choices: root.media?.iconChoices ?? []
            fallback: root.media?.fallback ?? "♪"
            family: root.media?.spec.font ?? Style.family
            tint: root.media?.tones.ink ?? Style.ink
            // Render once at the open size, keeping text fallbacks readable.
            size: 46
            scale: selected ? root.width * 0.8 / size : 1
            width: selected ? size : root.width * 0.8
        }
    }
    ClippingRectangle {
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        visible: !root.software && cover.status === Image.Ready
        Image {
            id: cover
            anchors.fill: parent
            source: root.artwork
            asynchronous: true
            sourceSize: Qt.size(192, 192)
            fillMode: Image.PreserveAspectCrop
            clip: true
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity {
                enabled: root.animate && !Style.reduced && cover.status === Image.Ready && !!root.media?.tones.motionEnabled
                NumberAnimation { duration: Style.navigationMs }
            }
        }
    }
    // Software rendering lacks shader masks. Match the image cache key used above.
    Loader {
        anchors.fill: parent
        active: root.software && cover.status === Image.Ready
        opacity: cover.opacity
        sourceComponent: Canvas {
            antialiasing: true
            property string loaded: ""
            readonly property string url: cover.source.toString()
            onUrlChanged: {
                if (loaded) unloadImage(loaded)
                loaded = url
                if (url) loadImage(url, cover.sourceSize)
                requestPaint()
            }
            onImageLoaded: requestPaint()
            onPaint: {
                if (!url || !isImageLoaded(url)) return
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.save()
                ctx.beginPath()
                ctx.roundedRect(0, 0, width, height, root.radius, root.radius)
                ctx.clip()
                const w = cover.paintedWidth
                const h = cover.paintedHeight
                ctx.drawImage(url, (width - w) / 2, (height - h) / 2, w, h)
                ctx.restore()
            }
        }
    }
}

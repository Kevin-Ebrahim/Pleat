pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    required property MediaState media
    required property var paper
    property bool animate: true
    property string artwork: media?.artUrl ?? ""
    readonly property alias image: cover
    height: width

    Loader {
        anchors.centerIn: parent
        active: cover.opacity < 1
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
    // Round the thumbnail on solid surfaces without a shader layer.
    Rectangle {
        anchors.fill: parent
        anchors.margins: -border.width
        color: "transparent"
        radius: 5 + root.width * 0.15
        border.width: Math.ceil(radius / 3)
        border.color: Array.isArray(root.paper) ? "transparent" : root.paper
        visible: cover.status === Image.Ready && border.color.a === 1
    }
}

pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property MediaState media
    required property var paper
    height: width

    Glyph {
        anchors.centerIn: parent
        choices: root.media?.iconChoices ?? []
        fallback: root.media?.fallback ?? "♪"
        family: root.media?.spec.font ?? Style.family
        size: Math.round(root.width * 0.8)
        tint: root.media?.tones.ink ?? Style.ink
        visible: cover.status !== Image.Ready
    }
    Image {
        id: cover
        anchors.fill: parent
        source: root.media ? root.media.artUrl : ""
        asynchronous: true
        sourceSize: Qt.size(192, 192)
        fillMode: Image.PreserveAspectCrop
        clip: true
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity { enabled: !Style.reduced; NumberAnimation { duration: 150 } }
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

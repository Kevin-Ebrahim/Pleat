pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets

Rectangle {
    id: root
    required property var entry
    required property var tones
    property bool large: false
    property bool playable: large && !!entry?.video
    readonly property url file: entry ? "file://" + entry.value.split("/").map(encodeURIComponent).join("/") : ""
    readonly property var player: movie.item
    readonly property bool failed: (software && !!entry?.video) || still.status === Image.Error || movie.status === Loader.Error || !!player?.failed
    function timestamp(ms) {
        const seconds = Math.floor(ms / 1000)
        return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0")
    }
    readonly property bool software: GraphicsInfo.api === GraphicsInfo.Software
    radius: software ? 0 : 7
    color: tones.line
    clip: true
    ClippingRectangle {
        id: mask
        anchors.fill: parent
        radius: root.radius
        color: "transparent"
        visible: !root.software
    }
    Item {
        parent: root.software ? root : mask.contentItem
        anchors.fill: parent
        Image {
            id: still
            anchors.fill: parent
            asynchronous: true
            source: root.entry?.video ? "" : root.file
            sourceSize: root.large ? Qt.size(800, 800) : Qt.size(300, 300)
            fillMode: root.large ? Image.PreserveAspectFit : Image.PreserveAspectCrop
        }
        Loader {
            id: movie
            anchors.fill: parent
            active: !root.software && !!root.entry?.video
            source: "QuickVideo.qml"
            onLoaded: {
                const video = root.player
                video.interactive = root.playable
                video.source = Qt.binding(() => root.file)
            }
        }
        Text {
            anchors.centerIn: parent
            text: root.large ? "No preview" : root.entry?.video ? "▶" : "?"
            color: root.tones.ink
            font.family: root.tones.family
            font.pixelSize: 12
            visible: root.failed
        }
        Rectangle {
            anchors { right: parent.right; bottom: parent.bottom; margins: 3 }
            visible: !!root.player?.duration && !root.large
            color: "#cc111111"
            height: 15; width: time.implicitWidth + 6; radius: 5
            Text {
                id: time
                anchors.centerIn: parent
                font.family: root.tones.family
                font.pixelSize: 10
                color: "white"
                text: root.timestamp(root.player?.duration ?? 0)
            }
        }
    }
}

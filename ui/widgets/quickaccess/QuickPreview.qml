pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import "../.."

Rectangle {
    id: root
    required property var entry
    required property var tones
    property bool large: false
    property bool fullSize: large
    property bool playable: large && !!entry?.video
    readonly property url file: entry ? "file://" + entry.value.split("/").map(encodeURIComponent).join("/") : ""
    readonly property string posterKey: entry?.video ? QuickPosters.key(entry) : ""
    property var poster: null
    onPosterKeyChanged: {
        poster = QuickPosters.frames.get(posterKey) ?? null
        if (posterKey && !poster) QuickPosters.request(entry, large)
    }
    Connections {
        target: root.posterKey && !root.poster ? QuickPosters : null
        function onAvailable(key, frame) {
            if (key === root.posterKey) root.poster = frame
        }
    }
    readonly property var player: movie.item
    property bool started: false
    readonly property bool starting: started && !failed && (!player || !player.ready)
    readonly property bool loading: still.status === Image.Loading || (!!posterKey && !poster)
    onFileChanged: started = false
    onEnabledChanged: if (!enabled) started = false
    function toggle() {
        if (player) player.toggle()
        else started = true
    }
    function prepareChange(pointer) {
        fade.stop()
        previous.source = ""
        if (!pointer || !tones.motionEnabled || started || still.status !== Image.Ready) return
        previous.source = still.source
        previous.opacity = 1
        Qt.callLater(reveal)
    }
    function reveal() {
        if (previous.source.toString() && !loading && !fade.running) fade.start()
    }
    onLoadingChanged: if (large && !loading) Qt.callLater(reveal)
    readonly property bool failed: playable ? software || movie.status === Loader.Error || !!player?.failed
        : entry?.video ? !!poster && !poster.image : still.status === Image.Error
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
            retainWhileLoading: root.large && !root.entry?.video
            source: root.entry?.video ? root.poster?.image ?? "" : root.file
            sourceSize: root.fullSize ? Qt.size(640, 640) : Qt.size(300, 300)
            fillMode: root.large ? Image.PreserveAspectFit : Image.PreserveAspectCrop
        }
        Image {
            id: previous
            anchors.fill: parent
            sourceSize: still.sourceSize
            fillMode: still.fillMode
            asynchronous: true
            NumberAnimation on opacity {
                id: fade
                running: false
                to: 0
                duration: Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
                onFinished: previous.source = ""
            }
        }
        Loader {
            id: movie
            anchors.fill: parent
            active: root.started && root.playable && !root.software
            asynchronous: true
            source: "QuickVideo.qml"
            onLoaded: {
                const video = root.player
                video.source = root.file
            }
        }
        Text {
            anchors.centerIn: parent
            text: root.entry?.video ? "▶" : root.large ? "No preview" : "?"
            color: root.tones.ink
            font.family: root.tones.family
            font.pixelSize: 12
            visible: root.failed || (!!root.entry?.video && !root.poster?.image && !root.player)
        }
        Rectangle {
            anchors { right: parent.right; bottom: parent.bottom; margins: 3 }
            visible: !!root.poster?.duration && !root.large
            color: "#cc111111"
            height: 15; width: time.implicitWidth + 6; radius: 5
            Text {
                id: time
                anchors.centerIn: parent
                font.family: root.tones.family
                font.pixelSize: 10
                color: "white"
                text: root.poster?.duration ?? ""
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import "../.."

Rectangle {
    id: root
    required property var entry
    required property var tones
    property bool large: false
    property bool showDuration: !large
    property bool fullSize: large
    property bool thumbnailWhileLoading: false
    property bool playable: large && !!entry?.video
    readonly property url file: entry ? StatePath.fileUrl(entry.value) : ""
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
    // Stop audio on Back, but keep the paused frame until the page fades out.
    onEnabledChanged: if (!enabled && started) {
        if (!player?.ready) started = false
        else if (player.playing) player.toggle()
    }
    onVisibleChanged: if (!visible) started = false
    function toggle() {
        if (player) player.toggle()
        else started = true
    }
    function prepareChange(pointer) {
        const interrupted = fade.running || loading
        fade.stop()
        previous.source = ""
        if (!pointer || interrupted || !tones.motionEnabled || started || still.status !== Image.Ready) return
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
        component Frame: QuickImage {
            id: frame
            anchors.centerIn: parent
            anchors.alignWhenCentered: false
            readonly property real factor: {
                if (!width || !height) return 1
                const xScale = parent.width / width
                const yScale = parent.height / height
                return root.large ? Math.min(xScale, yScale) : Math.max(xScale, yScale)
            }
            // A very thin image can fit between two pixel centres in the viewer.
            transform: Scale {
                origin.x: frame.width / 2
                origin.y: frame.height / 2
                xScale: Math.max(frame.factor, 1 / Math.max(1, frame.width))
                yScale: Math.max(frame.factor, 1 / Math.max(1, frame.height))
            }
        }
        // A keyboard jump can land outside both the grid and the strip.
        // Keep the last frame until the new thumbnail or full image is ready.
        Frame {
            id: thumbnail
            retainWhileLoading: true
            entry: root.thumbnailWhileLoading && still.status === Image.Loading ? root.entry : null
            fullSize: false
        }
        Frame {
            id: still
            entry: root.entry
            fullSize: root.fullSize
            videoPoster: root.poster?.image ?? ""
            visible: thumbnail.status !== Image.Ready
            retainWhileLoading: root.large && !root.entry?.video
        }
        Frame {
            id: previous
            entry: null
            source: ""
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
            text: root.large && root.failed ? "No preview" : root.entry?.video ? "▶" : "?"
            color: root.tones.ink
            font.family: root.tones.family
            font.pixelSize: 12
            visible: root.failed ? !root.poster?.image : !!root.entry?.video && !root.poster?.image && !root.player
        }
        Rectangle {
            anchors { right: parent.right; bottom: parent.bottom; margins: 3 }
            visible: root.showDuration && !!root.poster?.duration && width + 6 <= parent.width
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

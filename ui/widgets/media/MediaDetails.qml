pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    required property var media
    required property bool animate
    readonly property var tones: media.tones
    property bool island: false
    property bool showArtwork: true
    readonly property bool compact: !island && width < 265
    readonly property int gap: island ? 14 : compact ? 10 : 15
    readonly property int size: island ? 58 : compact ? 62 : 80
    height: island ? size : 84
    readonly property var snapshot: ({
        player: media.player?.dbusName, id: media.player?.uniqueId,
        title: media.track || (island ? media.playerName : "Untitled"), artist: media.data.artist,
        album: island ? "" : media.data.album, art: media.artUrl
    })
    property bool second: false
    function expectTrack(byPointer) {
        if (byPointer) keyboardTrack.stop()
        else keyboardTrack.restart()
    }
    Timer { id: keyboardTrack; interval: root.animate ? root.media.requestTimeoutMs : 0 }
    onSnapshotChanged: Qt.callLater(updateTrack)
    Component.onCompleted: updateTrack()

    // Keep the old text and cover together until the new track has faded in.
    function updateTrack() {
        const current = second ? b : a
        const old = current.track
        if (old && (old.id !== snapshot.id || old.player !== snapshot.player)) {
            if (animate && !keyboardTrack.running) second = !second
            keyboardTrack.stop()
        }
        const next = second ? b : a
        next.track = snapshot
    }

    component Sleeve: Rectangle {
        color: Qt.alpha(root.tones.accent, 0.12)
        Rectangle {
            anchors.centerIn: parent
            width: root.size * 0.76; height: width; radius: width / 2
            color: root.tones.paper
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    anchors.centerIn: parent
                    width: parent.width * (0.84 - index * 0.14); height: width; radius: width / 2
                    color: "transparent"
                    border.color: Qt.alpha(root.tones.accent, 0.22)
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 19; height: width; radius: width / 2
                color: root.tones.accent
                Rectangle {
                    anchors.centerIn: parent
                    width: 5; height: 5; radius: 3
                    color: root.tones.paper
                }
            }
        }
    }

    component Details: Item {
        id: details
        property var track: null
        readonly property alias coverRadius: tile.radius
        anchors.fill: parent
        visible: opacity > 0
        Behavior on opacity {
            enabled: root.animate && !keyboardTrack.running
            NumberAnimation {
                duration: Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }

        Loader {
            anchors.fill: tile
            active: !root.island && tile.image.status !== Image.Ready
            sourceComponent: Sleeve { radius: tile.radius }
        }
        MediaTile {
            id: tile
            visible: root.showArtwork
            width: root.size
            anchors.verticalCenter: parent.verticalCenter
            media: root.media
            artwork: details.track?.art ?? ""
            showIcon: root.island
            animate: root.animate && !root.island
        }

        Column {
            x: root.size + root.gap
            width: parent.width - x
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            RevealText {
                tones: root.tones
                width: parent.width
                font.pixelSize: root.island ? 15 : root.compact ? 14 : 16
                font.bold: true
                color: root.tones.ink
                text: details.track?.title ?? ""
            }
            RevealText {
                tones: root.tones
                width: parent.width
                font.pixelSize: root.compact ? 12 : 13
                text: details.track?.artist || (details.track?.album ? "" : root.media.playbackLabel)
                visible: !!text
            }
            RevealText {
                tones: root.tones
                width: parent.width
                opacity: 0.8
                text: details.track?.album ?? ""
                visible: !!text
            }
        }
    }
    Details { id: a; opacity: root.second ? 0 : 1 }
    Details { id: b; opacity: root.second ? 1 : 0 }

    PanelButton {
        id: raisePlayer
        visible: !!root.media.player?.canRaise
        anchors.verticalCenter: parent.verticalCenter
        width: root.size; height: width; radius: a.coverRadius
        tones: root.tones
        label: "Open " + root.media.playerName
        labelOpacity: 0
        color: Qt.alpha(tones.paper, 0.55 * highlight)
        onActivated: if (root.media.player?.canRaise) root.media.player.raise()
        Glyph {
            anchors.centerIn: parent
            opacity: raisePlayer.highlight
            family: root.tones.family
            icon: "󰏌"; fallback: "↗"
            size: 22
            tint: root.tones.ink
        }
    }
}

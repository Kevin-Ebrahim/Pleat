pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import "../.."

Item {
    id: root
    required property var media
    required property bool animate
    readonly property var tones: media.tones
    property bool island: false
    property bool showArtwork: true
    property var paper: tones.paper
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

    component Sleeve: Item {
        id: sleeveArt
        required property string art
        ClippingRectangle {
            id: sleeve
            anchors.verticalCenter: parent.verticalCenter
            width: root.size; height: width; radius: 12
            color: Qt.alpha(root.tones.accent, 0.12)
            visible: GraphicsInfo.api !== GraphicsInfo.Software
        }
        Item {
            // Software rendering has no shader support for rounded clipping.
            parent: sleeve.visible ? sleeve.contentItem : sleeveArt
            width: root.size; height: width
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                anchors.fill: parent
                radius: 12
                visible: !sleeve.visible
                color: Qt.alpha(root.tones.accent, 0.12)
            }
            Rectangle {
                anchors.centerIn: parent
                visible: cover.status !== Image.Ready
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
            Image {
                id: cover
                anchors.fill: parent
                source: sleeveArt.art ?? ""
                asynchronous: true
                sourceSize: Qt.size(192, 192)
                fillMode: Image.PreserveAspectCrop
                clip: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { enabled: root.animate; NumberAnimation { duration: Style.navigationMs } }
            }
        }
    }

    component Details: Item {
        id: details
        property var track: null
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
            width: root.size; height: width
            anchors.verticalCenter: parent.verticalCenter
            sourceComponent: root.island ? tile : sleeve
        }
        Component {
            id: sleeve
            Sleeve { art: details.track?.art ?? "" }
        }
        Component {
            id: tile
            MediaTile {
                visible: root.showArtwork
                media: root.media
                artwork: details.track?.art ?? ""
                paper: root.paper
                animate: false
            }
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
        width: root.size; height: width; radius: 12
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

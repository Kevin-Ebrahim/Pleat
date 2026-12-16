pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import Quickshell.Services.Mpris
import "../.."

Item {
    id: root
    required property var media
    required property bool animate
    readonly property var tones: media.tones
    readonly property bool compact: width < 265
    readonly property int size: compact ? 62 : 80
    height: 84
    readonly property string status: media.active ? "Playing"
        : media.player?.playbackState === MprisPlaybackState.Paused ? "Paused" : "Stopped"
    readonly property var snapshot: ({
        player: media.player?.dbusName, id: media.player?.uniqueId,
        title: media.track || "Untitled", artist: media.data.artist,
        album: media.data.album, art: media.player?.trackArtUrl ?? ""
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

    component Details: Item {
        id: details
        property var track: null
        anchors.fill: parent
        visible: opacity > 0
        Behavior on opacity { enabled: root.animate; NumberAnimation { duration: 180 } }

        ClippingRectangle {
            id: sleeve
            anchors.verticalCenter: parent.verticalCenter
            width: root.size; height: width; radius: 12
            color: Qt.alpha(root.tones.accent, 0.12)
            visible: GraphicsInfo.api !== GraphicsInfo.Software
        }
        Item {
            // Software rendering has no shader support for rounded clipping.
            parent: sleeve.visible ? sleeve.contentItem : details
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
                readonly property string url: details.track?.art ?? ""
                source: /^(file:\/\/\/|https:\/\/)/i.test(url) ? url : ""
                asynchronous: true
                sourceSize: Qt.size(192, 192)
                fillMode: Image.PreserveAspectCrop
                clip: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { enabled: root.animate; NumberAnimation { duration: Style.navigationMs } }
            }
        }

        Column {
            x: root.size + (root.compact ? 10 : 15)
            width: parent.width - x
            anchors.verticalCenter: parent.verticalCenter
            spacing: 3
            Text {
                id: title
                width: parent.width
                font.family: root.tones.family
                font.pixelSize: root.compact ? 14 : 16
                font.bold: true
                color: root.tones.ink
                text: details.track?.title ?? ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                id: artist
                width: parent.width
                font.family: root.tones.family
                font.pixelSize: root.compact ? 12 : 13
                color: root.tones.muted
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                text: details.track?.artist || (details.track?.album ? "" : root.status)
                visible: !!text
            }
            Text {
                id: album
                width: parent.width
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.muted
                opacity: 0.8
                textFormat: Text.PlainText
                elide: Text.ElideRight
                maximumLineCount: 1
                text: details.track?.album ?? ""
                visible: !!text
            }
            HoverHandler {
                id: hover
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            }
        }
        PanelHint {
            tones: root.tones
            label: [title.text, artist.text, album.text].filter(Boolean).join("\n")
            requested: hover.hovered && (title.truncated || artist.truncated || album.truncated)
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
        color: hovered || activeFocus ? Qt.alpha(root.tones.paper, 0.55) : "transparent"
        onActivated: if (root.media.player?.canRaise) root.media.player.raise()
        Glyph {
            anchors.centerIn: parent
            opacity: raisePlayer.hovered || raisePlayer.activeFocus ? 1 : 0
            HoverFade on opacity { enabled: root.tones.motionEnabled && !raisePlayer.activeFocus }
            family: root.tones.family
            icon: "󰏌"; fallback: "↗"
            size: 22
            tint: root.tones.ink
        }
    }
}

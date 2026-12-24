pragma ComponentBehavior: Bound
import QtQuick
import "../.."

MediaPages {
    id: root
    property PopupPage islandPage
    readonly property bool replacesIslandHeading: true
    playback: body
    surface: islandPage?.islandHeader?.background ?? Style.paper
    readonly property real frameWidth: islandPage?.host.moving ? islandPage.host.targetWidth : islandPage?.host.width ?? width
    readonly property real foldInset: Math.max(0, (width - frameWidth) / 2 + 8)
    readonly property int artworkSize: details.size
    readonly property int artworkGap: details.gap
    readonly property int artworkSlot: artworkSize + artworkGap

    readonly property Component islandHeader: Component {
        Item {
            id: controlsHeader
            readonly property IslandHeader header: parent as IslandHeader
            Keys.onEscapePressed: if (!root.handleEscape()) root.islandPage?.host.dismiss(true)

            MediaPlayerSelector {
                id: players
                media: root.media
                island: true
                popupPage: root.islandPage
                alignRight: controlsHeader.header.onRight
                showIndicator: width >= 42
                anchors.verticalCenter: parent.verticalCenter
                x: controlsHeader.header.primaryX(width)
                height: Math.min(32, parent.height)
                width: Math.min(implicitWidth, Math.max(Style.panelIconButtonSize, controlsHeader.header.primaryRoom(queueAction)))
                visible: !root.showingQueue
                onSwitched: byPointer => details.expectTrack(byPointer)
            }
            MouseArea {
                id: closePlayer
                anchors.fill: players
                visible: players.visible && !players.enabled
                hoverEnabled: true
                PanelHint {
                    tones: players.tones
                    label: players.displayText
                    requested: players.truncated && closePlayer.containsMouse && !closePlayer.pressed
                }
                cursorShape: Qt.PointingHandCursor
                onClicked: root.islandPage.host.dismiss()
                Accessible.role: Accessible.Button
                Accessible.name: "Close " + root.media.playerName
                Accessible.onPressAction: root.islandPage.host.dismiss(true)
            }
            MediaQueueButton {
                id: queueAction
                panel: root
                anchors.verticalCenter: parent.verticalCenter
                x: controlsHeader.header.actionX(width, players)
            }
            PanelBackButton {
                visible: root.showingQueue
                anchors.verticalCenter: parent.verticalCenter
                x: controlsHeader.header.primaryX(width)
                tones: root.tones
                onActivated: byPointer => root.showQueue(false, byPointer)
            }
            Text {
                visible: root.showingQueue && !controlsHeader.header.paired
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, controlsHeader.header.room)
                text: root.media.playerName
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.muted
            }
        }
    }

    Column {
        id: body
        visible: !root.showingQueue
        width: parent.width
        x: root.slide
        opacity: root.progress

        Item {
            width: parent.width
            height: details.height + 4
            MediaDetails {
                id: details
                media: root.media
                x: root.foldInset
                width: parent.width
                island: true
                // The moving cover owns the artwork until the fold lands.
                showArtwork: root.islandPage?.host.reveal === 1
                animate: showArtwork && root.tones.motionEnabled && !Style.reduced
            }
        }
        MediaSeekBar {
            id: timeline
            media: root.media
            x: root.foldInset
            width: Math.max(0, parent.width - 2 * x)
            height: 28
            thumbSize: 12
            sampleInterval: 500
            // A half-second playback tick often advances less than one pixel.
            minimumAnimationDistance: 1
        }

        Item {
            id: transport
            x: root.foldInset
            width: Math.max(0, parent.width - 2 * x)
            // Even hour-long timestamps must fit at the minimum popup width.
            readonly property bool stacked: parent.width < 278
            // A live stream replaces the track with a divider at the same height.
            height: controls.height + (stacked ? 22 : 0) + (root.media.timed ? 0 : timeline.height)
            Rectangle {
                visible: !timeline.visible
                y: (height + parent.height - controls.height) / 2; width: parent.width; height: 1
                color: root.tones.line
            }
            Text {
                font.family: root.tones.family
                color: root.tones.muted
                visible: timeline.visible
                y: transport.stacked ? 0 : (controls.height - height) / 2
                font.pixelSize: 12
                width: transport.stacked ? parent.width / 2 : controls.x - 2
                text: root.media.formatTime(timeline.seconds)
            }
            MediaTransport {
                id: controls
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                media: root.media
                compact: true
                onTrackRequested: byPointer => details.expectTrack(byPointer)
            }
            MediaDuration {
                media: root.media
                seconds: timeline.seconds
                remaining: false
                y: transport.stacked ? -5 : (controls.height - height) / 2
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

MediaPages {
    id: root
    playback: controls

    readonly property Component panelHeader: Component {
        Item {
            PanelBackButton {
                id: back
                visible: root.showingQueue
                tones: root.tones
                onActivated: byPointer => root.showQueue(false, byPointer)
            }
            PanelTitle {
                id: heading
                visible: !compactSummary.active
                tones: root.tones
                x: back.visible ? back.titleX : 0
                width: root.showingQueue ? Math.max(0, playerLabel.x - x - 6) : Math.max(0, (queueAction.visible ? queueAction.x : players.x) - 4)
                text: root.showingQueue ? "Queue" : root.media.title
            }
            Loader {
                id: compactSummary
                active: !!root.queueView?.headerSummary
                sourceComponent: root.queueView?.summary ?? null
                x: back.titleX
                width: parent.width - x
                height: parent.height
            }
            MediaQueueButton {
                id: queueAction
                panel: root
                anchors.right: players.left
                anchors.rightMargin: 2
            }
            Text {
                id: playerLabel
                visible: root.showingQueue && !compactSummary.active
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                color: root.tones.muted
                font.family: root.tones.family
                font.pixelSize: 13
                text: root.media.playerName
                width: Math.min(implicitWidth, parent.width * 0.42)
                elide: Text.ElideRight
                textFormat: Text.PlainText
            }
            MediaPlayerSelector {
                id: players
                anchors.right: parent.right
                visible: !root.showingQueue
                width: Math.min(parent.width - Math.min(parent.width * 0.42, heading.implicitWidth + 8)
                                - (queueAction.visible ? queueAction.width + 2 : 0), implicitWidth)
                height: parent.height
                media: root.media
                onSwitched: byPointer => details.expectTrack(byPointer)
            }
        }
    }

    Column {
        id: controls
        visible: !root.showingQueue
        width: parent.width
        x: root.slide
        opacity: root.progress
        MediaDetails {
            id: details
            width: parent.width
            media: root.media
            animate: root.tones.motionEnabled && !Style.reduced
        }
        MediaTimeline {
            width: parent.width
            media: root.media
            z: 1
        }

        Item {
            width: parent.width; height: 54
            MediaTransport {
                anchors.centerIn: parent
                media: root.media
                onTrackRequested: byPointer => details.expectTrack(byPointer)
            }
        }
    }
}

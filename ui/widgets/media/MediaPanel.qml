pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

NavigablePanel {
    id: root
    required property var media
    tones: media.tones
    readonly property MprisPlayer player: media.player

    readonly property var queue: media.queue
    property bool showingQueue: false
    property Item queueButton
    readonly property MediaQueue queueView: upcoming.item as MediaQueue
    property bool pointerNavigation: false
    property color queuePaper: queueView?.artworkPaper ?? tones.paper
    Behavior on queuePaper {
        enabled: root.pointerNavigation && root.tones.motionEnabled && !Style.reduced
        ColorAnimation {
            duration: Style.navigationMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    readonly property color paper: tones.paper
    readonly property var panelBackground: queuePaper === paper ? null : [queuePaper, paper]
    contentHeight: showingQueue ? upcoming.implicitHeight : controls.implicitHeight

    function showQueue(show, byPointer = false) {
        pointerNavigation = byPointer
        navigate(byPointer, show)
        showingQueue = show
        forceActiveFocus()
        if (!byPointer) {
            if (show) queueView?.focusList()
            else queueButton?.forceActiveFocus()
        }
    }
    function handleEscape() {
        if (!showingQueue) return false
        if (!queueView?.cancelDrag()) showQueue(false)
        return true
    }
    onPlayerChanged: {
        showingQueue = false
        Qt.callLater(root.queue.refresh)
    }
    Component.onCompleted: Qt.callLater(queue.refresh)

    readonly property Component panelHeader: Component {
        Item {
            PanelBackButton {
                id: back
                visible: root.showingQueue
                tones: root.tones
                onActivated: root.showQueue(false, pointerActivation)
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
            PanelIconButton {
                id: queueAction
                Component.onCompleted: root.queueButton = this
                anchors.right: players.left
                anchors.rightMargin: 2
                visible: root.queue.available && !root.showingQueue
                tones: root.tones
                label: "Up next"
                icon: "󰲸"
                fallback: "≡"
                onActivated: root.showQueue(true, pointerActivation)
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
            PanelSelector {
                id: players
                anchors.right: parent.right
                visible: !root.showingQueue
                width: Math.min(parent.width - Math.min(parent.width * 0.42, heading.implicitWidth + 8)
                                - (queueAction.visible ? queueAction.width + 2 : 0),
                                source.implicitWidth + 16 + (enabled ? 19 : 0))
                height: parent.height
                enabled: root.media.players.length > 1 || !!root.media.pinned
                tones: root.tones
                Accessible.name: "Choose player, " + displayText
                displayText: root.media.playerName
                alignRight: true
                tintSelection: true
                inlineReveal: true
                optionHeight: 46
                maxVisibleOptions: 4.5
                menuWidth: Math.min(parent.width, 264)
                // Keep the model stable when a title changes under the pointer.
                model: [{player: null}, ...root.media.players.map(p => ({player: p}))]
                selectedIndex: root.media.pinned ? model.findIndex(o => o.player === root.media.pinned) : 0
                describe: option => {
                    const p = option.player
                    if (!p) return {label: "Automatic", icon: "󰁨", fallback: "A"}
                    const name = root.media.nameOf(p)
                    return {
                        label: name, subtitle: root.media.titleOf(p),
                        icon: "app:" + (p.desktopEntry || name.toLowerCase()), fallback: "♪",
                        statusIcon: p.isPlaying ? "󰐊" : p.playbackState === MprisPlaybackState.Paused ? "󰏤" : "",
                        statusFallback: p.isPlaying ? "▶" : "Ⅱ"
                    }
                }
                contentItem: Text {
                    id: source
                    text: players.displayText
                    textFormat: Text.PlainText
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignRight
                    rightPadding: 4
                    elide: Text.ElideRight
                    font.family: root.tones.family
                    font.pixelSize: 13
                    color: players.enabled ? root.tones.accent : root.tones.muted
                }
                onActivated: index => {
                    const previous = root.player
                    root.media.pinned = model[index]?.player ?? null
                    if (previous !== root.player) details.expectTrack(pointerDismissal)
                }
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

    Loader {
        id: upcoming
        width: parent.width
        x: root.slide
        opacity: root.progress
        active: root.showingQueue
        sourceComponent: MediaQueue { media: root.media; topPaper: root.queuePaper }
    }
}

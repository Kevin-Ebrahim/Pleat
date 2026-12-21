pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

NavigablePanel {
    id: root
    required property var media
    tones: media.tones
    readonly property MprisPlayer player: media.player

    required property Item playback
    readonly property var queue: media.queue
    property bool showingQueue: false
    property Item queueButton
    readonly property MediaQueue queueView: upcoming.item as MediaQueue
    property bool pointerNavigation: false
    readonly property color queuePaper: paperFade.value
    ColorFade {
        id: paperFade
        motionEnabled: root.pointerNavigation && root.tones.motionEnabled && !Style.reduced
        target: root.queueView?.artworkPaper ?? root.tones.paper
        duration: Style.navigationMs
        curve: Style.feedbackEase
    }
    property var surface: media.spec.popup?.background
    readonly property color paper: tones.paper
    readonly property var panelBackground: queuePaper === paper ? null : [queuePaper, paper]
    contentHeight: showingQueue ? upcoming.implicitHeight : playback.implicitHeight

    function showQueue(show, byPointer = false) {
        pointerNavigation = byPointer
        navigate(byPointer, show)
        showingQueue = show
        if (show) {
            navigationFocus.enter(queueButton, null)
            if (!byPointer) queueView?.focusList()
        } else navigationFocus.restore(byPointer)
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

    Loader {
        id: upcoming
        width: parent.width
        x: root.slide
        opacity: root.progress
        active: root.showingQueue
        sourceComponent: MediaQueue {
            media: root.media
            surface: root.surface
            topPaper: root.queuePaper
        }
    }
}

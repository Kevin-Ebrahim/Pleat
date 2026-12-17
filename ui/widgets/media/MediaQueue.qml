pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property MediaState media
    readonly property var tones: media.tones
    readonly property SonoraQueue queue: media.queue
    readonly property real space: page?.bodyLimit ?? Infinity
    readonly property int rowHeight: Math.max(40, Math.min(space, 50))
    readonly property int summaryHeight: 40
    readonly property bool headerSummary: space < rowHeight + summaryHeight
    readonly property bool narrow: width < 240
    readonly property var upcoming: queue.rows
    readonly property PopupPage page: {
        for (let item = parent; item; item = item.parent)
            if (item instanceof PopupPage) return item as PopupPage
        return null
    }
    readonly property string total: {
        if (!upcoming.length || upcoming.some(row => row.duration <= 0)) return ""
        const seconds = upcoming.reduce((sum, row) => sum + row.duration, 0)
        if (seconds < 60) return "<1 min"
        const minutes = Math.round(seconds / 60)
        if (minutes < 60) return minutes + " min"
        return Math.floor(minutes / 60) + "h" + (minutes % 60 ? " " + minutes % 60 + "m" : "")
    }
    readonly property int track: media.player?.uniqueId ?? -1
    readonly property bool shuffled: !!media.player?.shuffle
    onTrackChanged: Qt.callLater(queue.refresh)
    onShuffledChanged: Qt.callLater(queue.refresh)
    Component.onCompleted: Qt.callLater(queue.refresh)
    Timer {
        // MPRIS has no signal for edits made in Sonora's queue.
        running: root.visible && root.enabled && !drag.pressed && !root.queue.writing
        interval: 6000
        repeat: true
        onTriggered: root.queue.refresh()
    }

    function focusList() { list.forceActiveFocus() }
    function cancelDrag() {
        if (!drag.pressed) return false
        drag.start = -1
        drag.from = -1
        return true
    }
    component Label: Text {
        textFormat: Text.PlainText
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        elide: Text.ElideRight
        maximumLineCount: 1
    }
    component Song: Item {
        id: song
        required property string title
        required property string artist
        required property string art
        property int size: Math.min(34, root.rowHeight - 12)
        MediaTile {
            width: song.size
            anchors.verticalCenter: parent.verticalCenter
            media: root.media
            artwork: song.art
            paper: root.tones.paper
        }
        Column {
            x: song.size + 9
            width: Math.max(0, parent.width - x)
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            Label {
                id: title
                width: parent.width
                font.pixelSize: 13
                color: root.tones.ink
                text: song.title
            }
            Label {
                id: artist
                visible: !!text
                width: parent.width
                text: song.artist
            }
        }
        HoverHandler { id: hover }
        PanelHint {
            tones: root.tones
            topBoundary: viewport
            requested: hover.hovered && !drag.pressed && !motion.scrolling && (title.truncated || artist.truncated)
            label: [song.title, song.artist].filter(Boolean).join("\n")
        }
    }
    Item {
        id: playing
        width: parent.width
        height: 56
        visible: root.space >= height + 9 + root.summaryHeight + root.rowHeight
        Song {
            width: transport.x - 6; height: parent.height
            title: root.queue.clean(root.media.track) || "Untitled"
            artist: root.queue.clean(root.media.data.artist)
            art: root.media.artUrl
            size: root.narrow ? 32 : 44
        }
        MediaTransport {
            id: transport
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            media: root.media
            compact: true
            showPrevious: false
        }
    }
    Item { visible: playing.visible; width: 1; height: 8 }
    Rectangle { visible: playing.visible; width: parent.width; height: 1; color: root.tones.line }

    // Reuse the header slot if a separate summary would hide the first track.
    Loader {
        width: parent.width
        active: !root.headerSummary
        sourceComponent: root.summary
    }
    readonly property Component summary: Component {
        Item {
            id: strip
            implicitHeight: root.summaryHeight
            readonly property bool failed: !!root.queue.error && !root.queue.stale
            Label {
                visible: !strip.failed || !root.headerSummary
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: strip.failed ? -9 : 0
                width: parent.width - (undo.visible ? undo.width : status.width) - 4
                color: root.tones.ink
                text: {
                    if (root.queue.removing) return root.headerSummary ? "Removed" : "Track removed"
                    const count = root.upcoming.length + (root.queue.truncated ? "+" : "")
                    return root.headerSummary && width < 95 ? "Next " + count : "Up next · " + count
                }
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 10
            }
            Label {
                id: status
                visible: !strip.failed || !root.headerSummary
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: strip.failed ? -9 : 0
                text: root.queue.removing ? "" : root.queue.stale ? "Unavailable"
                    : root.queue.writing ? "Saving…" : !root.upcoming.length ? ""
                    : !root.queue.editable ? "Read only" : root.total
            }
            Label {
                visible: strip.failed
                width: parent.width
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: root.headerSummary ? 0 : 9
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 10
                text: root.queue.error
                color: root.tones.accent
            }
            PanelButton {
                id: undo
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: !!root.queue.removing
                tones: root.tones
                label: "Undo"
                secondary: true
                onActivated: root.queue.undo()
            }
        }
    }

    Item {
        id: viewport
        width: parent.width
        // The outer page should never scroll the transport off screen.
        height: Math.max(root.rowHeight, Math.min(6 * root.rowHeight, list.count * root.rowHeight,
            root.space - y))
        clip: true

        Label {
            anchors.centerIn: parent
            visible: !list.count
            text: root.queue.stale ? "Queue unavailable" : "Nothing queued"
        }
        ListView {
            id: list
            anchors.fill: parent
            activeFocusOnTab: count > 0
            boundsBehavior: Flickable.StopAtBounds
            PanelScroll on contentY { id: motion; widget: root.media }
            ListHover { id: hover; parent: list; scrollBehavior: motion }
            function refreshRows() {
                root.cancelDrag()
                const top = contentY - originY
                const selected = currentIndex
                model = root.upcoming
                forceLayout()
                currentIndex = Math.min(count - 1, Math.max(0, selected))
                contentY = originY + Math.max(0, Math.min(top, contentHeight - height))
            }
            Component.onCompleted: refreshRows()
            Connections {
                target: root
                function onUpcomingChanged() { list.refreshRows() }
            }
            Keys.onPressed: event => {
                const direction = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0
                if (direction) hover.keyboardNavigation = true
                if (direction && (event.modifiers & Qt.ControlModifier)) {
                    const target = currentIndex + direction
                    if (root.queue.editable && target >= 0 && target < count) {
                        root.queue.move(currentIndex, target)
                        currentIndex = target
                        positionViewAtIndex(target, ListView.Contain)
                    }
                    event.accepted = true
                }
            }
            Keys.onDeletePressed: root.queue.remove(currentIndex)
            delegate: Item {
                id: row
                required property int index
                required property var modelData
                width: list.width; height: root.rowHeight
                readonly property bool focused: list.activeFocus && ListView.isCurrentItem
                readonly property bool pointed: pointer.hovered && hover.hoverEnabled && drag.from < 0
                HoverHandler { id: pointer }
                Rectangle {
                    width: parent.width; height: parent.height
                    radius: 9
                    visible: drag.from !== row.index
                    y: drag.from < 0 ? 0 : row.index > drag.from && row.index <= drag.to ? -height
                        : row.index < drag.from && row.index >= drag.to ? height : 0
                    Behavior on y {
                        enabled: drag.from >= 0 && root.tones.motionEnabled && !Style.reduced
                        NumberAnimation { duration: Style.navigationMs; easing.type: Easing.OutCubic }
                    }
                    color: row.pointed ? root.tones.line : Qt.alpha(root.tones.line, 0)
                    HoverFade on color { enabled: root.tones.motionEnabled && !row.focused }
                    border.width: row.focused ? root.tones.focusWidth : 0
                    border.color: root.tones.accent
                    Glyph {
                        visible: root.queue.editable && list.count > 1
                        x: 1
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "󰇝"; fallback: "⋮"; size: 15
                        tint: root.tones.muted
                    }
                    Song {
                        x: 18; height: parent.height
                        width: parent.width - x - Math.max(44, duration.implicitWidth + 12)
                        title: row.modelData.title
                        artist: row.modelData.artist
                        art: row.modelData.art
                    }
                    Label {
                        id: duration
                        anchors.right: parent.right
                        anchors.rightMargin: 7
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !remove.visible
                        text: row.modelData.duration ? root.media.formatTime(row.modelData.duration) : ""
                    }
                    PanelIconButton {
                        id: remove
                        visible: root.queue.editable && (row.pointed || row.focused)
                        activeFocusOnTab: false
                        anchors.right: parent.right
                        anchors.rightMargin: 3
                        anchors.verticalCenter: parent.verticalCenter
                        tones: root.tones
                        label: "Remove " + row.modelData.title
                        icon: "󰅖"; fallback: "×"
                        onActivated: root.queue.remove(row.index)
                    }
                }
            }
        }
        // Keep the grab outside the delegate so it survives auto-scrolling.
        MouseArea {
            id: drag
            width: parent.width - 40; height: parent.height
            enabled: root.queue.editable && list.count > 1
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property int from: -1
            property int start
            property real offset
            readonly property real dragY: Math.max(0, Math.min(height - root.rowHeight, mouseY - offset))
            readonly property int to: Math.max(0, Math.min(list.count - 1,
                Math.round((dragY + list.contentY - list.originY) / root.rowHeight)))
            onPressed: mouse => {
                motion.stop()
                start = list.indexAt(1, mouse.y + list.contentY)
                offset = mouse.y + list.contentY - list.originY - start * root.rowHeight
            }
            onPositionChanged: mouse => {
                if (pressed && start >= 0 && Math.abs(mouse.y + list.contentY - list.originY - start * root.rowHeight - offset) > 5)
                    from = start
            }
            onReleased: mouse => {
                const origin = from
                from = -1
                if (origin >= 0 && mouse.x >= 0 && mouse.x < viewport.width && mouse.y >= 0 && mouse.y < height)
                    root.queue.move(origin, to)
            }
            onCanceled: from = -1
            Timer {
                interval: 32; repeat: true
                running: drag.from >= 0 && (drag.mouseY < 18 || drag.mouseY > drag.height - 18)
                onTriggered: list.contentY = Math.max(list.originY,
                    Math.min(motion.bottomY, list.contentY + (drag.mouseY < 18 ? -8 : 8)))
            }
        }
        Rectangle {
            visible: drag.from >= 0
            y: drag.dragY; height: root.rowHeight; width: parent.width
            color: Qt.tint(root.tones.paper, Qt.alpha(root.tones.accent, 0.12))
            radius: 9
            Song {
                readonly property var entry: root.upcoming[drag.from]
                x: 18; width: parent.width - 28; height: parent.height
                title: entry?.title ?? ""
                artist: entry?.artist ?? ""
                art: entry?.art ?? ""
            }
        }
    }
}

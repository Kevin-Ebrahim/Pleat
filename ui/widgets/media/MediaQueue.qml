pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import "../.."

Column {
    id: root
    required property MediaState media
    readonly property var tones: media.tones
    readonly property SonoraQueue queue: media.queue
    readonly property real space: page?.bodyLimit ?? Infinity
    readonly property int rowHeight: Math.max(40, Math.min(space, 50))
    readonly property int summaryHeight: 40
    readonly property bool headerSummary: !page?.joined && space < rowHeight + summaryHeight
    readonly property bool narrow: width < 240
    required property color topPaper
    required property var surface
    readonly property color paper: page?.joined && !customGradient ? surface ?? tones.paper : tones.paper
    readonly property bool customGradient: Array.isArray(surface)
    readonly property color artworkPaper: !media.artUrl || current.image.status === Image.Error
        || customGradient || paper.a < 1 ? paper : Qt.tint(paper, artwork.tint)
    // Match the scroll fades and lifted row to the surface behind them.
    function paperAt(y) {
        if (!page || !page.height || topPaper === paper) return paper
        return Qt.tint(topPaper, Qt.alpha(paper, Math.min(1, Math.max(0, (page.bodyY + y) / page.height))))
    }
    readonly property var upcoming: queue.rows
    // Keep fast writes visually quiet. The queue still locks edits immediately.
    Timer { id: saveDelay; interval: 350; running: root.queue.writing }
    readonly property bool saving: queue.writing && !saveDelay.running
    readonly property bool showEditable: queue.editable || (queue.writing && !saving)
    readonly property PopupPage page: {
        for (let item = parent; item; item = item.parent)
            if (item instanceof PopupPage) return item as PopupPage
        return null
    }
    readonly property string total: {
        if (queue.truncated || !upcoming.length || upcoming.some(row => row.duration <= 0)) return ""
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
        running: root.visible && root.enabled && !drag.pressed && !root.swiping && !root.queue.writing
        interval: 6000
        repeat: true
        onTriggered: root.queue.refresh()
    }

    readonly property string swipeLeft: media.spec.queue?.swipe_left ?? "remove"
    readonly property string swipeRight: media.spec.queue?.swipe_right ?? "play_next"
    function swipeLabel(action) {
        if (action === "play_next") return "Play next"
        if (action === "play_last") return "Play last"
        return "Remove"
    }
    property SwipeDismiss swiping: null
    Settings {
        id: hints
        location: "file:" + Quickshell.statePath("media-queue.ini")
        property bool swipeSeen: false
    }
    // Only the face moves. The gesture must always start at the user's press.
    property real peek: 0
    readonly property int removeDirection: swipeLeft === "remove" ? -1 : swipeRight === "remove" ? 1 : 0
    readonly property bool canPeek: visible && enabled && removeDirection !== 0 && queue.editable
        && tones.motionEnabled && !Style.reduced && list.count > 0 && list.atYBeginning
        && !list.activeFocus && !motion.scrolling && !swiping && !drag.pressed
    onSwipingChanged: if (!swiping) settlePeek()
    function settlePeek() {
        if (touch.pressed || swiping || !peek || settle.running) return
        if (tones.motionEnabled && !Style.reduced) settle.start()
        else peek = 0
    }
    onCanPeekChanged: if (!canPeek) {
        preview.stop()
        settlePeek()
    }
    Timer {
        interval: 500
        running: root.canPeek && !hints.swipeSeen
        onTriggered: {
            hints.swipeSeen = true
            preview.start()
        }
    }
    SequentialAnimation {
        id: preview
        NumberAnimation {
            target: root; property: "peek"
            // Leave the start of the title inside the viewport.
            to: root.removeDirection * Math.min(root.rowHeight - 2, list.width / 4)
            duration: 250
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
        PauseAnimation { duration: 320 }
        onFinished: root.settlePeek()
    }
    NumberAnimation {
        id: settle
        target: root; property: "peek"; to: 0
        duration: 200
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
    function focusList() { list.forceActiveFocus() }
    function cancelDrag() {
        if (swiping) {
            swiping.cancel()
            return true
        }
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
        property string cachedArt: ""
        property bool prominent: false
        property int size: Math.min(35, root.rowHeight - 12)
        readonly property alias image: tile.image
        MediaTile {
            id: tile
            width: song.size
            anchors.verticalCenter: parent.verticalCenter
            media: root.media
            property string failedCache: ""
            artwork: song.cachedArt && song.cachedArt !== failedCache ? song.cachedArt : song.art
            image.onStatusChanged: {
                if (image.status === Image.Error && tile.artwork === song.cachedArt)
                    failedCache = song.cachedArt
            }
            animate: false
        }
        Column {
            x: song.size + 10
            width: Math.max(0, parent.width - x)
            spacing: 2
            anchors.verticalCenter: parent.verticalCenter
            RevealText {
                tones: root.tones
                revealEnabled: !root.swiping && !drag.pressed && !motion.scrolling
                width: parent.width
                font.pixelSize: song.prominent && !root.narrow ? 14 : 13
                font.bold: song.prominent
                color: root.tones.ink
                text: song.title
            }
            RevealText {
                tones: root.tones
                revealEnabled: !root.swiping && !drag.pressed && !motion.scrolling
                visible: !!text
                width: parent.width
                text: song.artist
            }
        }
    }
    component Playback: MediaTransport {
        anchors.verticalCenter: parent.verticalCenter
        media: root.media
        compact: true
        showTrackButtons: false
    }
    Item {
        id: playing
        width: parent.width
        height: 56
        visible: root.space >= height + summaryGap.height + root.summaryHeight + root.rowHeight
        // Match the tile’s URL and decode size so Qt can reuse the cached cover.
        Canvas {
            id: artwork
            width: 12; height: 12
            opacity: 0
            property color tint: "transparent"
            property string loaded: ""
            readonly property string cover: !root.page?.joined && !root.customGradient && root.paper.a === 1
                && current.image.status === Image.Ready ? current.image.source.toString() : ""
            onCoverChanged: {
                if (loaded) unloadImage(loaded)
                loaded = cover
                if (cover) loadImage(cover, current.image.sourceSize)
            }
            onImageLoaded: requestPaint()
            onPaint: {
                if (!cover || !isImageLoaded(cover)) return
                const ctx = getContext("2d")
                ctx.clearRect(0, 0, width, height)
                ctx.drawImage(cover, 0, 0, width, height)
                const pixels = ctx.getImageData(0, 0, width, height).data
                let r = 0, g = 0, b = 0, alpha = 0
                for (let i = 0; i < pixels.length; i += 4) {
                    r += pixels[i]
                    g += pixels[i + 1]
                    b += pixels[i + 2]
                    alpha += pixels[i + 3]
                }
                if (!alpha) { tint = "transparent"; return }
                // Limit brightness without amplifying noise on nearly black covers.
                const gain = 0.8 / Math.max(64 * width * height, r, g, b)
                const strength = root.paper.hslLightness > 0.5 ? 0.15 : 0.3
                tint = Qt.rgba(r * gain, g * gain, b * gain, strength)
            }
        }
        Song {
            id: current
            prominent: true
            width: transport.x - 6
            height: parent.height
            title: root.media.track || "Untitled"
            artist: root.media.data.artist
            art: root.media.artUrl
            size: root.narrow ? 32 : 46
        }
        Playback {
            id: transport
            anchors.right: parent.right
        }
    }
    Item { id: summaryGap; visible: playing.visible; width: 1; height: 12 }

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
            Playback {
                id: shortcut
                visible: !playing.visible
                height: Math.min(32, strip.height)
            }
            readonly property real start: shortcut.visible ? shortcut.width + 8 : 0
            Label {
                visible: !strip.failed && width > 0
                anchors.verticalCenter: parent.verticalCenter
                x: strip.start
                width: Math.max(0, parent.width - x - (undo.visible ? undo.width : status.visible ? status.width : 0) - 4)
                color: root.tones.ink
                font.bold: true
                text: {
                    const removed = root.queue.removing
                    if (removed === 1) return root.headerSummary ? "Removed" : "Track removed"
                    if (removed) return removed + (root.headerSummary ? " removed" : " tracks removed")
                    const count = root.upcoming.length + (root.queue.truncated ? "+" : "")
                    return root.headerSummary && width < 95 ? "Next " + count : "Up next · " + count
                }
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 10
            }
            Label {
                id: status
                visible: !strip.failed && strip.width - strip.start >= implicitWidth + 60
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.queue.removing ? "" : root.queue.stale ? "Unavailable"
                    : root.saving ? "Saving…" : !root.upcoming.length ? ""
                    : !root.showEditable ? "Read only" : root.total
            }
            Label {
                visible: strip.failed
                x: strip.start
                width: parent.width - x
                anchors.verticalCenter: parent.verticalCenter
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
        readonly property int inset: Math.min(Style.rowInset, Style.hoverGlowBlur)
        x: -inset
        width: parent.width + 2 * inset
        // The outer page should never scroll the transport off screen.
        height: Math.max(root.rowHeight, Math.min(6 * root.rowHeight, list.count * root.rowHeight,
            root.space - y))
        clip: true

        Label {
            anchors.centerIn: parent
            visible: !list.count
            text: root.queue.stale ? "Queue unavailable" : "Nothing queued"
        }
        // The lifted track keeps the same text bounds, duration and grip as its slot.
        component TrackFace: Rectangle {
            id: face
            required property var entry
            readonly property int actionInset: drag.reserved ? drag.width + 6 : viewport.inset
            width: parent.width; height: root.rowHeight
            radius: 9
            Item {
                id: grip
                // Draw the grip in device pixels so half-pixel row offsets cannot thicken a stroke.
                readonly property real ratio: Screen.devicePixelRatio || 1
                readonly property int stroke: Math.max(1, Math.round(ratio))
                readonly property int pitch: Math.round(4 * ratio)
                width: Math.round(13 * ratio)
                height: 2 * pitch + stroke
                transformOrigin: Item.Right
                scale: 1 / ratio
                visible: drag.reserved
                opacity: root.showEditable ? 1 : 0.45
                anchors.right: parent.right
                anchors.rightMargin: viewport.inset
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        y: index * grip.pitch
                        width: grip.width
                        height: grip.stroke
                        color: root.tones.muted
                        opacity: 0.7
                    }
                }
            }
            Song {
                x: viewport.inset; height: parent.height
                width: Math.max(0, parent.width - x - duration.anchors.rightMargin - Math.max(32, duration.implicitWidth) - 6)
                title: face.entry?.title ?? ""
                artist: face.entry?.artist ?? ""
                art: face.entry?.art ?? ""
                cachedArt: face.entry?.cachedArt ?? ""
            }
            Label {
                id: duration
                anchors.right: parent.right
                anchors.rightMargin: face.actionInset
                anchors.verticalCenter: parent.verticalCenter
                text: face.entry?.duration ? root.media.formatTime(face.entry.duration) : ""
            }
        }
        ListView {
            id: list
            anchors.fill: parent
            activeFocusOnTab: count > 0
            boundsBehavior: Flickable.StopAtBounds
            TapHandler {
                id: touch
                enabled: (root.canPeek && !hints.swipeSeen) || root.peek !== 0
                gesturePolicy: TapHandler.DragThreshold
                onPressedChanged: {
                    if (pressed) {
                        hints.swipeSeen = true
                        preview.stop()
                        settle.stop()
                    } else {
                        // Let the swipe handler take over before starting the return.
                        Qt.callLater(root.settlePeek)
                    }
                }
            }
            PanelScroll on contentY { id: motion; widget: root.media }
            ListHover { id: hover; parent: list; scrollBehavior: motion }
            readonly property bool keyboardTarget: activeFocus && hover.keyboardNavigation && !!currentItem
                && currentItem.y >= contentY && currentItem.y + currentItem.height <= contentY + height
            onActiveFocusChanged: {
                hover.keyboardNavigation = activeFocus
                if (activeFocus && currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
            }
            function moveBySwipe(index, playNext) {
                // An insertion above the viewport should only close the swiped row's gap.
                const top = contentY - originY
                root.queue.move(index, playNext ? 0 : count - 1)
                if (playNext && top >= root.rowHeight)
                    contentY = Math.min(motion.bottomY, originY + top + root.rowHeight)
            }
            function refreshRows() {
                root.cancelDrag()
                // A playback refresh can remove tracks above both the viewport and focus.
                const top = contentY - originY
                const first = Math.floor(top / root.rowHeight)
                function retainedIndex(index) {
                    const uid = model?.[index]?.uid
                    const next = uid ? root.upcoming.findIndex(row => row.uid === uid) : -1
                    return next < 0 ? index : next
                }
                const selected = retainedIndex(currentIndex)
                // A vanished selection must not transfer Delete to the next track.
                if (keyboardTarget && !root.queue.preview && model?.[currentIndex]?.uid
                        && model[currentIndex].uid !== root.upcoming[selected]?.uid)
                    hover.keyboardNavigation = false
                const shift = first > 0 && !root.queue.preview ? retainedIndex(first) - first : 0
                model = root.upcoming
                forceLayout()
                currentIndex = Math.min(count - 1, Math.max(0, selected))
                contentY = originY + Math.max(0, Math.min(top + shift * root.rowHeight, contentHeight - height))
            }
            Component.onCompleted: refreshRows()
            Connections {
                target: root
                function onUpcomingChanged() { list.refreshRows() }
            }
            Keys.onPressed: event => {
                const direction = event.key === Qt.Key_Up ? -1 : event.key === Qt.Key_Down ? 1 : 0
                if (!direction || !count || root.swiping || drag.pressed) return
                motion.stop()
                const reorder = !!(event.modifiers & Qt.ControlModifier)
                const revealOnly = reorder && !keyboardTarget
                hover.keyboardNavigation = true
                if (revealOnly || (direction < 0 && currentIndex === 0) || (direction > 0 && currentIndex === count - 1)) {
                    positionViewAtIndex(currentIndex, ListView.Contain)
                    event.accepted = true
                    return
                }
                const target = currentIndex + direction
                event.accepted = true
                if (target < 0 || target >= count || (reorder && !root.queue.editable)) return
                if (reorder) root.queue.move(currentIndex, target)
                currentIndex = target
                positionViewAtIndex(target, ListView.Contain)
            }
            Keys.onDeletePressed: {
                if (keyboardTarget && !root.swiping && !drag.pressed) root.queue.remove(currentIndex)
            }
            delegate: Item {
                id: row
                required property int index
                required property var modelData
                width: list.width; height: root.rowHeight
                readonly property bool focused: list.keyboardTarget && ListView.isCurrentItem
                readonly property bool pointed: pointer.hovered && hover.hoverEnabled && drag.from < 0
                HoverHandler { id: pointer; acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad }
                Accessible.role: Accessible.ListItem
                Accessible.name: [modelData.title, modelData.artist].filter(Boolean).join(", ")
                function available(action) {
                    if (action === "remove") return root.queue.canRemove
                    if (!root.queue.editable) return false
                    if (action === "play_next") return index > 0
                    return action === "play_last" && !root.queue.truncated && index < list.count - 1
                }
                readonly property real reveal: slot.x + shift.x
                readonly property string action: reveal < 0 ? root.swipeLeft : root.swipeRight
                readonly property string hint: [
                    swipe.allowLeft ? "← " + root.swipeLabel(root.swipeLeft) : "",
                    swipe.allowRight ? "→ " + root.swipeLabel(root.swipeRight) : ""
                ].filter(Boolean).join("   ")
                Accessible.description: root.queue.canRemove ? [hint, "Delete to remove"].filter(Boolean).join(". ") : ""
                readonly property color actionColor: action === "remove" ? Style.config.theme.palette.red : root.tones.accent
                Rectangle {
                    // The viewport clips the strip to the exposed side of the row.
                    width: parent.width
                    visible: row.reveal !== 0
                    transform: Translate {
                        x: Math.sign(row.reveal) * Math.min(0, Math.abs(row.reveal) - row.width)
                    }
                    height: parent.height
                    radius: slot.radius
                    color: row.actionColor
                    opacity: swipe.armed ? 0.24 : 0.10
                    HoverFade on opacity { enabled: swipe.animate; duration: Style.feedbackMs }
                }
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property real inset: Math.min(root.rowHeight, Math.abs(row.reveal)) / 2
                    x: (row.reveal < 0 ? parent.width - inset : inset) - width / 2
                    opacity: Math.max(0, Math.min(1, (Math.abs(row.reveal) - width) / width))
                    tint: row.actionColor
                    property real emphasis: swipe.armed && swipe.animate ? 1.16 : 1
                    scale: swipe.animate ? (0.95 + 0.05 * opacity) * emphasis : 1
                    Behavior on emphasis {
                        enabled: swipe.animate
                        NumberAnimation { duration: Style.navigationMs; easing.type: Easing.OutBack }
                    }
                    icon: row.action === "remove" ? "󰆴" : row.action === "play_next" ? "󰒭" : "󰁆"
                    fallback: row.action === "remove" ? "−" : row.action === "play_next" ? "↑" : "↓"
                    size: 16
                }
                Item {
                    width: parent.width - (drag.reserved ? drag.width : 0)
                    height: parent.height
                    SwipeDismiss {
                        id: swipe
                        allowLeft: row.available(root.swipeLeft)
                        allowRight: row.available(root.swipeRight)
                        enabled: (allowLeft || allowRight) && !drag.pressed && !exit.running
                            && (!root.swiping || root.swiping === swipe)
                        distance: row.width
                        offset: shift
                        animate: root.tones.motionEnabled && !Style.reduced
                        onActiveChanged: {
                            if (active) {
                                motion.stop()
                                hover.keyboardNavigation = false
                                hints.swipeSeen = true
                                root.swiping = swipe
                            } else if (root.swiping === swipe) root.swiping = null
                        }
                        onDismissed: {
                            const action = shift.x < 0 ? root.swipeLeft : root.swipeRight
                            if (!row.available(action)) {
                                swipe.cancel()
                            } else if (action === "remove") {
                                if (animate) exit.start()
                                else row.removeTrack()
                            } else {
                                shift.x = 0
                                list.moveBySwipe(row.index, action === "play_next")
                            }
                        }
                    }
                }
                function removeTrack() {
                    shift.x = 0
                    if (root.upcoming[index]?.uid === modelData.uid) root.queue.remove(index)
                }
                NumberAnimation {
                    id: exit
                    target: shift; property: "x"; to: Math.sign(shift.x) * row.width
                    duration: Style.navigationMs; easing.type: Easing.OutCubic
                    onFinished: row.removeTrack()
                }
                TrackFace {
                    id: slot
                    x: row.index === 0 ? root.peek : 0
                    entry: row.modelData
                    visible: drag.from !== row.index
                    transform: Translate {
                        id: shift
                        onXChanged: if (row.index === 0 && x * root.peek < 0 && !settle.running) settle.start()
                        y: drag.from < 0 ? 0 : row.index > drag.from && row.index <= drag.to ? -root.rowHeight
                            : row.index < drag.from && row.index >= drag.to ? root.rowHeight : 0
                        Behavior on y {
                            enabled: drag.pressed && drag.start >= 0 && root.tones.motionEnabled && !Style.reduced
                            NumberAnimation {
                                duration: Style.navigationMs
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Style.feedbackEase
                            }
                        }
                    }
                    color: colorFade.value
                    ColorFade {
                        id: colorFade
                        motionEnabled: root.tones.motionEnabled && hover.hoverEnabled && !row.focused
                        target: drag.droppedUid && drag.droppedUid === row.modelData.uid ? drag.tint
                            : Qt.alpha(root.tones.ink, row.pointed ? Style.rowHoverOpacity : 0)
                    }
                    border.width: row.focused ? root.tones.focusWidth : 0
                    border.color: root.tones.accent
                }
            }
        }
        component EdgeFade: Rectangle {
            id: fade
            required property bool atBottom
            width: parent.width
            height: Math.min(20, parent.height / 3)
            y: atBottom ? parent.height - height : 0
            rotation: atBottom ? 180 : 0
            visible: !root.customGradient && root.paper.a === 1 && !list.keyboardTarget && drag.from < 0
                && (atBottom ? !list.atYEnd : !list.atYBeginning)
            readonly property color shade: root.paperAt(viewport.y + (atBottom ? viewport.height : 0))
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(fade.shade, 0.9) }
                GradientStop { position: 1; color: Qt.alpha(fade.shade, 0) }
            }
        }
        EdgeFade { atBottom: false }
        EdgeFade { atBottom: true }
        // Keep the grab outside the delegate so it survives auto-scrolling.
        MouseArea {
            id: drag
            anchors.right: parent.right
            width: 2 * viewport.inset + 13; height: parent.height
            readonly property bool reserved: root.queue.hasIds && list.count > 1
            enabled: reserved && root.showEditable && !root.swiping
            acceptedButtons: root.queue.editable ? Qt.LeftButton : Qt.NoButton
            preventStealing: true
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            property int from: -1
            readonly property color tint: Qt.alpha(root.tones.accent, 0.12)
            property string droppedUid: ""
            property int start
            property real offset
            readonly property real dragY: Math.max(0, Math.min(height - root.rowHeight, mouseY - offset))
            readonly property int to: Math.max(0, Math.min(list.count - 1,
                Math.round((dragY + list.contentY - list.originY) / root.rowHeight)))
            onPressed: mouse => {
                hover.keyboardNavigation = false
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
                if (origin >= 0 && x + mouse.x >= 0 && x + mouse.x < viewport.width && mouse.y >= 0 && mouse.y < height) {
                    // Start the replacement delegate at the lifted colour until hover takes over.
                    droppedUid = root.upcoming[origin].uid
                    root.queue.move(origin, to)
                    Qt.callLater(() => drag.droppedUid = "")
                }
            }
            onCanceled: from = -1
            Timer {
                interval: 32; repeat: true
                running: drag.from >= 0 && (drag.mouseY < 18 || drag.mouseY > drag.height - 18)
                onTriggered: list.contentY = Math.max(list.originY,
                    Math.min(motion.bottomY, list.contentY + (drag.mouseY < 18 ? -8 : 8)))
            }
        }
        TrackFace {
            visible: drag.from >= 0
            entry: root.upcoming[drag.from]
            y: drag.dragY
            color: Qt.tint(root.paperAt(viewport.y + y + height / 2), drag.tint)
        }
    }
}

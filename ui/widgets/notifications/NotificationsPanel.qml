pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import Quickshell
import Quickshell.Io

Column {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    property bool loaded: false
    property bool readFailed: false
    property bool storedLive: false
    property int popupCount: 0
    readonly property bool hasLive: popupCount < 0 ? storedLive : popupCount > 0
    property var latest: []
    property string expandedKey: ""
    property double now: Date.now()
    spacing: 10

    Component.onCompleted: {
        stateSource.expanded = true
        refresh()
    }
    Component.onDestruction: if (stateSource) {
        if (loaded && !readFailed && !expandedKey && !batchMotion.running)
            stateSource.historyHeight = list.height
        stateSource.expanded = false
    }

    function refresh() {
        if (!feed.running) feed.running = true
        if (!popups.running) popups.running = true
    }
    // Transient popups never reach the store. Older plugins lack count.
    Process {
        id: popups
        command: ["timeout", "-k", "1", "3", "omarchy-shell", "notifications", "count"]
        stdout: StdioCollector { id: countOutput }
        onExited: code => {
            const value = countOutput.text.trim()
            root.popupCount = code === 0 && /^\d+$/.test(value) ? Number(value) : -1
        }
    }
    // Keep message text in the popup, outside the provider and status IPC.
    Process {
        id: feed
        command: ["timeout", "-k", "1", "3",
                  Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "notification-feed"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            let data = null
            if (code === 0) {
                try { data = JSON.parse(output.text) } catch (e) {}
            }
            root.readFailed = !Array.isArray(data?.items)
            root.loaded = true
            root.storedLive = !root.readFailed && data.hasLive
            root.latest = root.readFailed ? [] : data.items
            if (!batchMotion.running) rows.refresh()
        }
    }
    Timer {
        running: root.visible
        interval: 2000
        repeat: true
        onTriggered: {
            root.now = Date.now()
            root.refresh()
        }
    }
    Connections {
        target: root.stateSource
        function onPopupsDismissed() {
            confirmation.restart()
            refreshFeed.restart()
        }
    }
    Timer { id: confirmation; interval: 1400 }
    // The list crossfades with the empty caption. On Undo the cards follow
    // in reading order, except when reversing a transition already in flight.
    component CardFade: SequentialAnimation {
        id: fade
        required property int delay
        property real value: 1
        PauseAnimation { duration: batchMotion.stagger ? fade.delay : 0 }
        NumberAnimation {
            target: fade; property: "value"
            to: batchMotion.restoring ? 1 : 0
            duration: batchMotion.restoring ? 180 : 125
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
        }
    }
    ParallelAnimation {
        id: batchMotion
        property bool restoring: false
        property bool stagger: false
        property real panelHeight
        property int firstIndex: 0
        property var arrivals: []
        CardFade { id: contentFade; delay: 0 }
        CardFade { id: first; delay: 0 }
        CardFade { id: second; delay: 35 }
        CardFade { id: rest; delay: 80 }
        NumberAnimation {
            target: batchMotion; property: "panelHeight"
            to: batchMotion.restoring ? list.height : empty.height
            duration: Style.reduced ? 0 : batchMotion.restoring ? 245 : 180
            easing.type: Easing.BezierSpline
            easing.bezierCurve: batchMotion.restoring ? [0.23, 1, 0.32, 1, 1, 1] : [0.77, 0, 0.175, 1, 1, 1]
        }
        onFinished: rows.refresh()

        function run(restore, animate) {
            const reversing = running
            const currentHeight = stack.height
            stop()
            if (!animate || !root.tones.motionEnabled) {
                rows.refresh()
                list.forceLayout()
                return
            }
            restoring = restore
            stagger = restore && !reversing && !Style.reduced
            if (!reversing) {
                first.value = second.value = rest.value = restore ? 0 : 1
                // Notifications received after Clear stay visible during Undo.
                arrivals = restore ? rows.keys() : []
                contentFade.value = arrivals.length ? 1 : first.value
            }
            if (restore) {
                rows.refresh()
                list.forceLayout()
            }
            firstIndex = Math.max(0, list.indexAt(1, list.contentY + list.spacing))
            panelHeight = currentHeight
            start()
        }
        function presence(index, key) {
            if (!running) return 1
            if (arrivals.includes(key)) return contentFade.value
            if (index <= firstIndex) return first.value
            return index === firstIndex + 1 ? second.value : rest.value
        }
    }
    // Allow Omarchy to finish moving live files into history.
    Timer {
        id: refreshFeed
        interval: 180
        onTriggered: root.refresh()
    }
    ListModel {
        id: rows
        function keys() {
            return Array.from({length: count}, (_, i) => get(i).key)
        }
        function refresh() {
            sync(root.latest.filter(item => !root.stateSource.dismissedKeys.has(item.key)))
        }
        // A popup moving into history retains its focus and expansion.
        function sync(items) {
            for (let i = 0; i < items.length; i++) {
                let j = i
                while (j < count && get(j).key !== items[i].key) j++
                if (j === count) insert(i, items[i])
                else {
                    if (i !== j) move(j, i, 1)
                    set(i, items[i])
                }
            }
            if (root.expandedKey && !items.some(item => item.key === root.expandedKey)) root.expandedKey = ""
            if (count > items.length) remove(items.length, count - items.length)
        }
    }

    component Caption: Text {
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
    }

    RadioToggle {
        width: parent.width
        tones: root.tones
        checked: root.stateSource.dnd
        busy: root.stateSource.busy
        enabled: !root.stateSource.unavailable
        icon: "󰂛"; fallback: "Z"
        label: "Do Not Disturb"
        onToggled: root.stateSource.request("setDnd", [checked ? "off" : "on"])
    }
    Caption {
        width: parent.width
        visible: !!text
        text: root.stateSource.unavailable ? "Notifications unavailable" : root.stateSource.error
        color: root.tones.accent
    }
    Rectangle { width: parent.width; height: 1; color: root.tones.line }
    Item {
        id: header
        readonly property int count: batchMotion.running && !batchMotion.restoring ? 0 : rows.count
        width: parent.width; height: 29
        Caption {
            anchors.verticalCenter: parent.verticalCenter
            width: (dismiss.visible ? dismiss.x : clearAll.x) - 6
            text: header.count && width >= 88 ? "Recent · " + header.count : "Recent"
        }
        PanelButton {
            id: dismiss
            visible: root.hasLive || confirmation.running
            anchors.right: clearAll.visible ? clearAll.left : parent.right
            anchors.rightMargin: clearAll.visible ? 4 : 0
            width: height
            tones: root.tones
            label: ""
            Accessible.name: "Dismiss popups"
            enabled: !root.stateSource.unavailable
            onActivated: if (!confirmation.running) root.stateSource.request("dismissAll")
            Glyph {
                anchors.centerIn: parent
                family: root.tones.family
                icon: confirmation.running ? "󰄬" : "󱏬"
                fallback: confirmation.running ? "✓" : "×"
                tint: confirmation.running ? root.tones.accent : root.tones.ink
            }
            Timer {
                id: hint
                interval: 400
                running: dismiss.hovered && dismiss.visible && !confirmation.running
            }
        }
        Rectangle {
            id: tooltip
            visible: confirmation.running || (dismiss.visible && (dismiss.activeFocus || (dismiss.hovered && !hint.running)))
            anchors.bottom: parent.top
            anchors.bottomMargin: 2
            x: Math.min(parent.width - width, dismiss.x + (dismiss.width - width) / 2)
            width: caption.implicitWidth + 16; height: 24; radius: 7
            color: root.tones.paper
            border.color: root.tones.line
            Caption {
                id: caption
                anchors.centerIn: parent
                text: confirmation.running ? "Popups dismissed" : dismiss.Accessible.name
                color: confirmation.running ? root.tones.accent : root.tones.ink
            }
        }
        PanelButton {
            id: clearAll
            anchors.right: parent.right
            visible: rows.count > 0 || root.stateSource.canUndo
            tones: root.tones
            label: root.stateSource.canUndo ? "Undo" : "Clear all"
            width: 88
            color: hovered || activeFocus ? tones.line : Qt.alpha(tones.line, 0)
            Rectangle {
                z: -1
                anchors.fill: parent
                radius: parent.radius
                color: Qt.alpha(clearAll.tones.ink, 0.07)
            }
            Behavior on color { enabled: root.tones.motionEnabled && !clearAll.activeFocus; ColorAnimation { duration: Style.feedbackMs } }
            onActivated: {
                if (root.stateSource.canUndo) {
                    root.stateSource.undoClear()
                    batchMotion.run(true, pointerActivation)
                    return
                }
                list.hideKeys(rows.keys(), true)
                batchMotion.run(false, pointerActivation)
            }
        }
    }
    function age(time) {
        const minutes = Math.floor((now - time) / 60000)
        if (minutes < 1) return "Now"
        if (minutes < 60) return minutes + "m"
        if (minutes < 1440) return Math.floor(minutes / 60) + "h"
        return Qt.formatDate(new Date(time), "d MMM")
    }

    Item {
        id: stack
        width: parent.width
        height: !root.loaded && root.stateSource.historyHeight ? root.stateSource.historyHeight
            : batchMotion.running && !Style.reduced ? batchMotion.panelHeight : list.height
        clip: batchMotion.running
        Caption {
            id: empty
            width: parent.width; height: 86
            readonly property real blend: batchMotion.running ? 1 - contentFade.value : list.visible ? 0 : 1
            y: !root.loaded ? (stack.height - height) / 2 : Style.reduced ? 0 : (1 - blend) * 8
            opacity: blend * blend
            visible: opacity > 0
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: 13
            text: !root.loaded ? "Loading…" : root.readFailed ? "History unavailable" : "No recent notifications"
        }
        ListView {
            id: list
            ListHover { id: listHover; parent: list; scrollBehavior: motion }
            visible: count > 0 || contentHeight > 0
            enabled: !batchMotion.running || batchMotion.restoring
            property bool animate: false
            // Undo only the scrolling needed to reveal the expanded message.
            property real readingTop: NaN
            PanelScroll on contentY {
                id: motion
                widget: root.stateSource
                onScrolled: list.readingTop = NaN
            }
            onCurrentIndexChanged: {
                motion.stop()
                readingTop = NaN
            }
            // Keep the text measure stable when expansion adds a scrollbar.
            width: parent.width - 8
            // Three regular cards and two gaps at the default font size.
            height: Math.min(267, Math.max(empty.height, contentHeight))
            model: rows
            spacing: 6
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            activeFocusOnTab: true
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Up || event.key === Qt.Key_Down) listHover.keyboardNavigation = true
                event.accepted = false
            }
            Keys.onReturnPressed: toggle(currentIndex)
            Keys.onEnterPressed: toggle(currentIndex)
            Keys.onSpacePressed: toggle(currentIndex)
            Keys.onDeletePressed: dismissCard(currentIndex)

            function hideKeys(keys, batch = false) {
                motion.stop()
                readingTop = NaN
                root.stateSource.hideKeys(keys, batch)
            }

            function dismissCard(index) {
                if (index < 0 || index >= rows.count) return
                hideKeys([rows.get(index).key])
                rows.remove(index)
            }

            function toggle(index, mouse = false) {
                motion.stop()
                const item = itemAtIndex(index) as NotificationCard
                if (!item?.expandable) return
                animate = mouse
                currentIndex = index
                if (!item.expanded && !item.reveal) readingTop = contentY
                root.expandedKey = item.expanded ? "" : item.key
            }

            delegate: NotificationCard {
                id: card
                width: list.width
                tones: root.tones
                age: root.age(time)
                expanded: expandable && key === root.expandedKey
                animate: list.animate
                scrolling: !listHover.hoverEnabled
                presence: batchMotion.presence(index, key)
                onPressed: motion.stop()
                onDismissed: list.dismissCard(index)
                onToggle: mouse => list.toggle(index, mouse)
                onHeightChanged: {
                    if (list.currentItem !== card || !isFinite(list.readingTop) || list.moving) return
                    const bottom = y + Math.min(height, list.height)
                    list.contentY = Math.max(list.readingTop, bottom - list.height)
                }
            }
        }
        Rectangle {
            id: indicator
            visible: list.contentHeight > list.height
            anchors.right: parent.right
            y: list.visibleArea.yPosition * list.height
            width: 3
            height: list.visibleArea.heightRatio * list.height
            radius: 1.5
            color: root.tones.muted
            property real strength: motion.scrolling ? 0.75 : 0.3
            Behavior on strength { NumberAnimation { duration: 120 } }
            opacity: batchMotion.running ? contentFade.value * strength : strength
        }
    }
}

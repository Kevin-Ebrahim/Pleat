pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

Column {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    property bool loaded: false
    property bool readFailed: false
    property bool hasLive: false
    property var latest: []
    property string expandedKey: ""
    property double now: Date.now()
    spacing: 10

    Component.onCompleted: {
        stateSource.expanded = true
        feed.running = true
    }
    Component.onDestruction: if (stateSource) stateSource.expanded = false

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
            root.hasLive = !root.readFailed && data.hasLive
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
            if (!feed.running) feed.running = true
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
    Timer {
        id: undo
        interval: 5000
        property var keys: []
        onTriggered: keys = []
    }
    NumberAnimation {
        id: batchMotion
        target: stack; property: "opacity"
        duration: 160; easing.type: Easing.OutCubic
        onFinished: {
            // Include any arrivals from a poll that finished mid-transition.
            rows.refresh()
            stack.opacity = 1
        }
        function run(restoring) {
            if (restoring || Style.reduced) rows.refresh()
            if (Style.reduced) return
            from = restoring ? 0 : 1
            to = 1 - from
            start()
        }
    }
    // Allow Omarchy to finish moving live files into history.
    Timer {
        id: refreshFeed
        interval: 180
        onTriggered: if (!feed.running) feed.running = true
    }
    ListModel {
        id: rows
        function refresh() {
            sync(root.latest.filter(item => !root.stateSource.dismissedKeys.includes(item.key)))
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
        readonly property bool showPopups: dismiss.visible || receipt.visible
        readonly property real popupWidth: Math.max(dismiss.width, receipt.implicitWidth)
        readonly property bool wrap: showPopups && width < clearAll.width + popupWidth + 100
        width: parent.width; height: wrap ? 62 : 29
        Caption {
            anchors.verticalCenter: clearAll.verticalCenter
            width: clearAll.x - 8 - (header.showPopups && !header.wrap ? header.popupWidth + 4 : 0)
            text: rows.count && width >= 88 ? "Recent · " + rows.count : "Recent"
        }
        Caption {
            id: receipt
            anchors.right: dismiss.right
            anchors.verticalCenter: dismiss.verticalCenter
            text: "Popups dismissed"
            color: root.tones.accent
            visible: opacity > 0
            opacity: confirmation.running ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 110 } }
        }
        PanelButton {
            id: dismiss
            visible: root.hasLive && !confirmation.running && !receipt.visible
            anchors.right: header.wrap ? parent.right : clearAll.left
            anchors.rightMargin: header.wrap ? 0 : 4
            anchors.bottom: parent.bottom
            tones: root.tones
            label: "Dismiss popups"
            enabled: !root.stateSource.unavailable
            onActivated: root.stateSource.request("dismissAll")
        }
        PanelButton {
            id: clearAll
            anchors.right: parent.right
            visible: rows.count > 0 || undo.running
            enabled: !batchMotion.running
            tones: root.tones
            label: undo.running ? "Undo" : "Clear all"
            width: 88
            color: hovered || activeFocus ? tones.line : Qt.alpha(tones.ink, 0.07)
            Behavior on color { ColorAnimation { duration: 100 } }
            onActivated: {
                if (undo.running) {
                    undo.stop()
                    root.stateSource.dismissedKeys = root.stateSource.dismissedKeys.filter(key => !undo.keys.includes(key))
                    batchMotion.run(true)
                    return
                }
                undo.keys = Array.from({length: rows.count}, (_, i) => rows.get(i).key)
                list.hideKeys(undo.keys)
                undo.restart()
                batchMotion.run(false)
            }
        }
    }
    Caption {
        visible: !stack.visible
        width: parent.width; height: 86
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.pixelSize: 13
        text: !root.loaded ? "Loading…" : root.readFailed ? "History unavailable" : "No recent notifications"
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
        height: 86 + (list.height - 86) * opacity
        clip: batchMotion.running
        enabled: !batchMotion.running
        visible: list.count > 0 || list.contentHeight > 0
        ListView {
            id: list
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
            height: Math.min(267, Math.max(86, contentHeight))
            model: rows
            spacing: 6
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            activeFocusOnTab: true
            Keys.onReturnPressed: toggle(currentIndex)
            Keys.onEnterPressed: toggle(currentIndex)
            Keys.onSpacePressed: toggle(currentIndex)
            Keys.onDeletePressed: dismissCard(currentIndex)

            function hideKeys(keys) {
                motion.stop()
                readingTop = NaN
                root.stateSource.dismissedKeys = [...root.stateSource.dismissedKeys, ...keys].slice(-100)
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
                scrolling: motion.scrolling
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
            opacity: motion.scrolling ? 0.75 : 0.3
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }
    }
}

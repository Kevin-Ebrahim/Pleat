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
            if (root.readFailed) rows.clear()
            else rows.sync(data.items)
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
    // Allow Omarchy to finish moving live files into history.
    Timer {
        id: refreshFeed
        interval: 180
        onTriggered: if (!feed.running) feed.running = true
    }
    ListModel {
        id: rows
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
        width: parent.width; height: 29
        Caption {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - (dismiss.visible || receipt.visible ? dismiss.width + 8 : 0)
            text: rows.count && width >= 88 ? "Recent · " + rows.count : "Recent"
        }
        Caption {
            id: receipt
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "Popups dismissed"
            color: root.tones.accent
            visible: opacity > 0
            opacity: confirmation.running ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 110 } }
        }
        PanelButton {
            id: dismiss
            visible: root.hasLive && !confirmation.running && !receipt.visible
            anchors.right: parent.right
            tones: root.tones
            label: "Dismiss popups"
            enabled: !root.stateSource.unavailable
            onActivated: root.stateSource.request("dismissAll")
        }
    }
    Caption {
        visible: !rows.count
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
        width: parent.width
        height: list.height
        visible: list.count > 0
        ListView {
            id: list
            property bool animate: false
            // Undo only the scrolling needed to reveal the expanded message.
            property real readingTop: NaN
            readonly property bool scrolling: moving || wheel.active || glide.running
            readonly property real bottomY: originY + Math.max(0, contentHeight - height)
            property real destination: 0
            property bool smoothing: false

            function stopScroll() {
                // A direct write interrupts the Behavior at the visible position.
                if (glide.running) contentY = Math.max(originY, Math.min(bottomY, Math.round(contentY)))
                readingTop = NaN
            }
            onMovementStarted: stopScroll()
            onCurrentIndexChanged: stopScroll()
            onBottomYChanged: if (glide.running && destination > bottomY) stopScroll()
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

            function scroll(angle, pixels, phase) {
                // Wayland supplies pixels for wheel notches too. A phased
                // gesture can round to zero pixels between small movements.
                const precise = phase !== Qt.NoScrollPhase || !angle
                const delta = precise ? -pixels * (root.stateSource.spec.trackpad_speed ?? 2) : -angle / 120 * 60
                if (!delta) return
                readingTop = NaN
                if (flicking) cancelFlick()
                // Accumulate wheel ticks. Reverse from the visible position.
                smoothing = !precise && !Style.reduced
                const continuing = smoothing && glide.running && (destination - contentY) * delta > 0
                const start = continuing ? destination : contentY
                destination = Math.max(originY, Math.min(bottomY, start + delta))
                contentY = destination
                smoothing = false
            }

            Behavior on contentY {
                enabled: list.smoothing
                SmoothedAnimation {
                    id: glide
                    velocity: -1
                    duration: 180
                    reversingMode: SmoothedAnimation.Immediate
                }
            }

            function toggle(index, mouse = false) {
                if (glide.running) stopScroll()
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
                scrolling: list.scrolling
                onPressed: if (glide.running) list.stopScroll()
                onToggle: mouse => list.toggle(index, mouse)
                onHeightChanged: {
                    if (list.currentItem !== card || !isFinite(list.readingTop) || list.moving) return
                    const bottom = y + Math.min(height, list.height)
                    list.contentY = Math.max(list.readingTop, bottom - list.height)
                }
            }
        }
        Item {
            anchors.fill: parent
            WheelHandler {
                id: wheel
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => list.scroll(event.angleDelta.y, event.pixelDelta.y, event.phase)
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
            opacity: list.scrolling ? 0.75 : 0.3
            Behavior on opacity { NumberAnimation { duration: 120 } }
        }
    }
}

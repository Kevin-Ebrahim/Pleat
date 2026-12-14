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
            let items = null
            if (code === 0) {
                try { items = JSON.parse(output.text) } catch (e) {}
            }
            root.readFailed = !Array.isArray(items)
            root.loaded = true
            if (root.readFailed) rows.clear()
            else rows.sync(items)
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
        label: width < 220 ? "Silence" : "Do Not Disturb"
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
            text: "Recent"
        }
        PanelButton {
            anchors.right: parent.right
            tones: root.tones
            label: "Dismiss popups"
            enabled: !root.stateSource.busy && !root.stateSource.unavailable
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

    ListView {
        id: list
        visible: count > 0
        width: parent.width
        height: Math.min(310, Math.max(86, contentHeight))
        model: rows
        spacing: 6
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        activeFocusOnTab: true
        Keys.onReturnPressed: toggle(currentIndex)
        Keys.onEnterPressed: toggle(currentIndex)
        Keys.onSpacePressed: toggle(currentIndex)

        function toggle(index) {
            if (index < 0 || index >= count) return
            currentIndex = index
            const key = rows.get(index).key
            root.expandedKey = root.expandedKey === key ? "" : key
            if (root.expandedKey) Qt.callLater(() => list.positionViewAtIndex(list.currentIndex, ListView.Contain))
        }

        delegate: Rectangle {
            id: card
            required property int index
            required property string key
            required property string app
            required property string summary
            required property string body
            required property bool urgent
            required property bool live
            required property double time
            readonly property bool expanded: key === root.expandedKey
            width: list.width
            height: content.implicitHeight + 22
            radius: 12
            color: pointer.containsMouse ? root.tones.line : Qt.alpha(root.tones.ink, 0.055)
            border.width: list.activeFocus && ListView.isCurrentItem ? 1 : 0
            border.color: root.tones.accent
            Accessible.role: Accessible.Button
            Accessible.name: [app, summary, body].filter(Boolean).join(". ")
            Accessible.onPressAction: list.toggle(index)

            Column {
                id: content
                x: 12; y: 11
                width: parent.width - 24
                spacing: 5
                Item {
                    width: parent.width; height: 16
                    Rectangle {
                        visible: card.live
                        anchors.verticalCenter: parent.verticalCenter
                        width: 6; height: 6; radius: 3
                        color: root.tones.accent
                    }
                    Caption {
                        x: card.live ? 12 : 0
                        width: parent.width - stamp.width - x - 8
                        text: card.app || "Notification"
                        color: root.tones.accent
                    }
                    Caption {
                        id: stamp
                        anchors.right: parent.right
                        text: (card.urgent ? "Urgent · " : "") + root.age(card.time)
                    }
                }
                Caption {
                    width: parent.width
                    font.pixelSize: 14
                    font.bold: true
                    color: root.tones.ink
                    text: card.summary || card.body
                    wrapMode: Text.Wrap
                    maximumLineCount: card.expanded ? 4096 : 1
                }
                Caption {
                    width: parent.width
                    visible: !!card.summary && !!card.body
                    font.pixelSize: 13
                    text: card.body
                    wrapMode: Text.Wrap
                    maximumLineCount: card.expanded ? 4096 : 1
                }
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: list.toggle(card.index)
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import Quickshell
import Quickshell.Io

WidgetState {
    id: root
    property bool connected: false
    property bool dnd: false
    property bool unavailable: false
    property string error: ""
    property string expected: ""
    property bool expanded: false
    property real historyHeight: 0
    property NotificationReadState readState: NotificationReadState { widgetId: root.spec.id }
    property bool pendingUnread: false
    readonly property bool unread: pendingUnread && !expanded
    readonly property var feedCommand: ["timeout", "-k", "1", "3",
        Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "notification-feed"]

    // Watch both store formats without loading message text into the bar.
    property Instantiator watchers: Instantiator {
        active: root.spec.omarchy_shell
        model: ["", "/history", "/live.json", "/history.json"]
        delegate: FileView {
            required property string modelData
            path: Quickshell.env("HOME") + "/.local/state/omarchy/notifications" + modelData
            preload: false
            printErrors: false
            watchChanges: true
            onFileChanged: changes.restart()
        }
    }
    signal feedChanged()
    property Timer debounce: Timer {
        id: changes
        interval: 100
        onTriggered: {
            if (root.expanded) root.feedChanged()
            else if (metadata.running) restart()
            else metadata.running = true
        }
    }
    property Process metadataProcess: Process {
        id: metadata
        command: root.feedCommand.concat(["--metadata"])
        stdout: StdioCollector { id: result }
        onExited: code => {
            if (code !== 0 || root.expanded) return
            const items = JSON.parse(result.text).items
            root.pendingUnread = items.some(item => !root.dismissedKeys.has(item.key) && root.readState.isNew(item))
        }
    }
    onExpandedChanged: if (!expanded) changes.restart()

    // Keep only identifiers across panel openings. Omarchy's dismiss-by-title
    // command can close unrelated popups with the same summary.
    readonly property var dismissedKeys: new Set()
    readonly property bool canUndo: undo.running
    property Timer undoWindow: Timer {
        id: undo
        interval: 5000
        property var keys: []
        onTriggered: keys = []
    }
    function hideKeys(keys, batch) {
        for (const key of keys) dismissedKeys.add(key)
        if (batch) {
            undo.keys = keys
            undo.restart()
        }
    }
    function undoClear() {
        undo.stop()
        for (const key of undo.keys) dismissedKeys.delete(key)
        undo.keys = []
    }
    signal popupsDismissed()
    readonly property bool busy: action.running || expected !== ""

    available: spec.omarchy_shell && connected
    active: dnd
    failed: unavailable || error !== ""
    symbol: dnd ? "󰂛" : "󰂚"
    data: ({available: available && !unavailable, dnd: available && !unavailable ? dnd : null})
    panel: Component { NotificationsPanel { stateSource: root } }

    // Omarchy owns the notification bus. Its IPC works with both generations
    // of the service, including popups that never go into the history store.
    function request(method, args = []) {
        if (!available || busy || unavailable) return
        error = ""
        probe.stale = probe.running
        action.method = method
        if (method === "setDnd") expected = args[0]
        action.exec(["timeout", "-k", "1", "3", "omarchy-shell", "notifications", method, ...args])
    }

    onTrigger: request("toggleDnd")
    onRefresh: if (spec.omarchy_shell && !probe.running && !action.running) probe.running = true
    Component.onCompleted: {
        refresh()
        if (spec.omarchy_shell) changes.start()
    }
    property Timer poll: Timer {
        interval: root.expanded ? 2500 : 15000
        running: root.spec.omarchy_shell
        repeat: true
        onTriggered: {
            root.refresh()
            if (!root.expanded) changes.restart()
        }
    }
    property Process actionProcess: Process {
        id: action
        property string method
        stdout: StdioCollector { id: reply }
        onExited: code => {
            const result = reply.text.trim()
            if (method === "dismissAll") {
                if (code !== 0 || result !== "ok") root.error = "Could not dismiss popups"
                else root.popupsDismissed()
            } else if (code !== 0 || !["on", "off"].includes(result)) {
                root.expected = ""
                root.error = "Could not change Do Not Disturb"
            } else if (method === "toggleDnd") root.expected = result
            Qt.callLater(root.refresh)
        }
    }
    property Process probeProcess: Process {
        id: probe
        property bool stale: false
        command: ["timeout", "-k", "1", "3", "omarchy-shell", "notifications", "isDnd"]
        stdout: StdioCollector { id: status }
        onExited: code => {
            if (stale) {
                stale = false
                Qt.callLater(root.refresh)
                return
            }
            const value = status.text.trim()
            root.unavailable = code !== 0 || !["on", "off"].includes(value)
            if (!root.unavailable) {
                root.connected = true
                root.dnd = value === "on"
                if (root.expected && value !== root.expected) root.error = "Do Not Disturb unchanged"
            }
            root.expected = ""
        }
    }
}

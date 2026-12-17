pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    required property bool enabled
    // The open panel owns the only process allowed to collect message text.
    property Process reader
    readonly property var command: ["timeout", "-k", "1", "3",
        Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "notification-feed"]
    signal metadata(var items)
    property bool pending: false
    property int popupCount: -1

    function refresh() {
        if (!enabled) return
        changes.stop()
        recovery.stop()
        if (summary.running || reader?.running) {
            pending = true
            return
        }
        pending = false
        const process = reader ?? summary
        process.running = true
    }
    function finished(expiresAt) {
        if (pending) {
            Qt.callLater(refresh)
            return
        }
        const fallback = 15000
        recovery.interval = expiresAt ? Math.max(1, Math.min(fallback, expiresAt - Date.now())) : fallback
        recovery.restart()
    }
    onReaderChanged: {
        popupCount = -1
        if (reader) refresh()
        else changes.restart()
    }
    Component.onCompleted: if (enabled) changes.start()
    property Instantiator watchers: Instantiator {
        active: root.enabled
        model: ["", "/history", "/live.json", "/history.json"]
        delegate: FileView {
            required property string modelData
            path: Quickshell.env("HOME") + "/.local/state/omarchy/notifications" + modelData
            preload: false
            printErrors: false
            watchChanges: true
            onFileChanged: root.changes.restart()
        }
    }
    property Timer changes: Timer { interval: 100; onTriggered: root.refresh() }
    // Recover missed file events and expire history even if the store is quiet.
    property Timer recovery: Timer {
        onTriggered: root.refresh()
    }
    property Process summary: Process {
        command: root.command.concat(["--metadata"])
        stdout: StdioCollector { id: result }
        onExited: code => {
            const data = code === 0 ? JSON.parse(result.text) : null
            if (data && !root.reader) root.metadata(data.items)
            root.finished(data?.expiresAt)
        }
    }

    // Transient popups have no store event. Older services lack count.
    property Timer transientPoll: Timer {
        running: !!root.reader
        interval: 2000
        repeat: true
        triggeredOnStart: true
        onTriggered: if (!root.popups.running) root.popups.running = true
    }
    property Process popups: Process {
        command: ["timeout", "-k", "1", "3", "omarchy-shell", "notifications", "count"]
        stdout: StdioCollector { id: countOutput }
        onExited: code => {
            const value = countOutput.text.trim()
            root.popupCount = code === 0 && /^\d+$/.test(value) ? Number(value) : -1
        }
    }
    function afterDismissal() {
        popupCount = 0
        settled.restart()
    }
    // Allow Omarchy to finish moving live files into history.
    property Timer settled: Timer { interval: 180; onTriggered: root.refresh() }
}

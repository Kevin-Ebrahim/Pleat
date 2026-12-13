import QtQuick
import Quickshell.Io

QtObject {
    id: root
    required property var spec
    property bool active: false
    property bool failed: false
    property bool refreshPending: false
    readonly property bool busy: action.running

    function refresh() {
        if (spec.status && !probe.running && !busy) probe.running = true
    }

    function trigger() {
        if (!busy) action.running = true
    }

    property Process action: Process {
        command: ["timeout", "-k", "1", "5"].concat(root.spec.action)
        onExited: code => {
            if (code !== 0) {
                root.failed = true
                console.warn(root.spec.id, "action failed", code)
            } else {
                root.failed = false
                if (root.probe.running) root.refreshPending = true
                else Qt.callLater(root.refresh)
            }
        }
    }

    property Process probe: Process {
        command: ["timeout", "-k", "1", "3"].concat(root.spec.status ?? [])
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.refreshPending) return
                try {
                    const state = JSON.parse(text)
                    if (typeof state.enabled !== "boolean") throw Error("expected boolean enabled")
                    root.active = state.enabled
                    root.failed = false
                } catch (error) {
                    if (!root.failed) console.warn(root.spec.id, "invalid status", error)
                    root.failed = true
                }
            }
        }
        onExited: code => {
            if (root.refreshPending) {
                root.refreshPending = false
                Qt.callLater(root.refresh)
            } else if (code !== 0) root.failed = true
        }
    }

    property Timer poll: Timer {
        running: !!root.spec.status
        interval: (root.spec.interval ?? 30) * 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}

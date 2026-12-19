pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

QtObject {
    id: root
    readonly property string executable: Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat"
    readonly property var metrics: [...LiveConfig.config.widgets, ...(LiveConfig.config.auxiliary ?? [])]
        .filter(w => w.source === "resources").reduce((all, w) => all.concat(w.metrics), [])
    readonly property string mode: metrics.includes("gpu") ? "gpu" : metrics.length ? "basic" : ""
    property var sample: ({})
    property var history: []
    signal preferencesChanged(string widgetId)

    function record(line) {
        if (!line.trim()) return
        const next = JSON.parse(line)
        const now = Date.now()
        const point = { time: now, cpu: next.cpu?.percent, ram: next.ram?.percent, gpu: next.gpu?.percent }
        history = history.filter(p => p.time >= now - 300000 && p.time < now).concat(point)
        sample = next
    }

    // Restart only when the set of requested hardware changes.
    property Instantiator workers: Instantiator {
        model: root.mode ? [root.mode] : []
        delegate: Process {
            id: worker
            required property string modelData
            command: [root.executable, "resource-feed"].concat(modelData === "gpu" ? ["--gpu"] : [])
            running: true
            stdout: SplitParser { onRead: data => root.record(data) }
            onExited: {
                root.sample = {}
                retry.start()
            }
            property Timer retry: Timer {
                interval: 3000
                onTriggered: worker.running = true
            }
        }
    }
}

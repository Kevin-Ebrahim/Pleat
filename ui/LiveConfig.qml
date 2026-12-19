pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    property var snapshot: {
        const saved = JSON.parse(Quickshell.env("PLEAT_SNAPSHOT"))
        const layout = saved.config
        // A running shell may still have the single-island launch format.
        // Keep it usable even if the next validation fails.
        if (layout.island && !layout.islands) {
            layout.islands = [
                {id: "bar.workspaces", position: "left", shape: "capsule", widgets: ["bar.workspaces"],
                 style: Object.assign({}, layout.bar.workspaces, {padding: 0})},
                {id: "bar.clock", position: "center", shape: "capsule", widgets: ["bar.clock"],
                 style: Object.assign({}, layout.bar.clock, {padding: 0})},
                {id: "island-1", position: "right", shape: "capsule", widgets: layout.widgets.map(w => w.id),
                 style: layout.island}
            ]
            delete layout.island
        }
        return saved
    }
    readonly property var config: snapshot.config
    property string error: ""
    property int revision: 1
    property var paths: snapshot.watch
    property bool refreshWatches: false
    property bool bundled: Quickshell.env("PLEAT_BUNDLED_LAYOUT") === "1"
    readonly property bool preview: Quickshell.env("PLEAT_WIDGET_PREVIEW") === "1"

    function reload() {
        debounce.restart()
    }

    // A QML reload reuses the launch environment. Its snapshot can predate
    // both the current layout on disk and the renderer's placement format.
    property Connections shellReload: Connections {
        target: Quickshell
        function onReloadCompleted() { root.reload() }
    }

    // Ordered settings, including selection keys, travel as arrays.
    function sameSettings(a: var, b: var): bool {
        if (a === b) return true
        if (!a || !b || typeof a !== "object" || typeof b !== "object") return false
        if (Array.isArray(a) !== Array.isArray(b)) return false
        const keys = Object.keys(a)
        if (keys.length !== Object.keys(b).length) return false
        for (const key of keys) {
            if (!sameSettings(a[key], b[key])) return false
        }
        return true
    }

    function receive(text) {
        // A newer save is already queued. Do not publish an intermediate edit.
        if (debounce.running) return
        try {
            const next = JSON.parse(text)
            if (next.error) {
                // Track new dependencies too, so adding a missing widget repairs the layout.
                const union = Array.from(new Set([...snapshot.watch, ...next.watch]))
                if (JSON.stringify(paths) !== JSON.stringify(union)) paths = union
                throw Error(next.error)
            }
            if (!next.config) throw Error("Missing configuration")
            error = ""
            if (JSON.stringify(paths) !== JSON.stringify(next.watch)) paths = next.watch
            // Creating a state directory can move a watch closer to a missing
            // theme file without changing any of the resolved settings.
            if (next.path !== snapshot.path) bundled = false
            if (next.path === snapshot.path && sameSettings(snapshot.config, next.config)) {
                snapshot.watch = next.watch
                return
            }
            snapshot = next
            revision++
        } catch (failure) {
            error = String(failure)
            console.warn("Pleat kept its previous configuration:", error)
        }
    }

    property Instantiator watchers: Instantiator {
        model: root.paths
        delegate: FileView {
            required property string modelData
            path: modelData
            printErrors: false
            watchChanges: true
            onFileChanged: {
                reload()
                if (root.paths.some(p => p.startsWith(modelData + "/"))) root.refreshWatches = true
                root.reload()
            }
        }
    }
    property Timer debounce: Timer {
        interval: 120
        onTriggered: {
            // A directory swap leaves the old files watched at unchanged paths.
            if (root.refreshWatches) {
                root.watchers.active = false
                root.watchers.active = true
                root.refreshWatches = false
            }
            if (root.validator.running) restart()
            else root.validator.running = true
        }
    }
    property Process validator: Process {
        command: {
            const pleat = Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat"
            if (root.preview) return [pleat, "widget", "check", root.snapshot.path, "--json"]
            return [pleat, "check", "--json"].concat(root.bundled ? [] : ["--config", root.snapshot.path])
        }
        stdout: StdioCollector { onStreamFinished: root.receive(text) }
    }
}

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

    // A request identifies a validation attempt, not a revision. Freeze its
    // outcome before another save can change the accepted settings.
    readonly property string session: Quickshell.instanceId + "-" + Date.now()
    property int sequence: 0
    property string pending: ""
    property var completed: []

    function request(): string {
        if (pending) finish("superseded")
        pending = session + "/" + (++sequence)
        reload()
        return pending
    }

    function result(id: string): string {
        if (!id.startsWith(session + "/")) return '{"state":"restarted"}'
        if (pending === id) return '{"state":"pending"}'
        return completed.find(r => r.id === id)?.data ?? '{"state":"expired"}'
    }

    function finish(state, details = null) {
        if (!pending) return
        const data = JSON.stringify({state, revision, profile: config.profile ?? "base",
            path: snapshot.path, error, details})
        completed.push({id: pending, data})
        if (completed.length > 32) completed.shift()
        pending = ""
    }

    function instances(layout: var): var {
        const items = Object.create(null)
        for (const spec of layout.widgets.concat(layout.auxiliary ?? []))
            items[spec.id] = {spec, places: []}
        for (const island of layout.islands) {
            const activities = island.dynamic?.activities ?? []
            const lists = [island.widgets, ...(Array.isArray(activities)
                ? [activities] : [activities.left ?? [], activities.right ?? []])]
            lists.forEach((list, side) => list.forEach((id, index) => {
                if (items[id]) items[id].places.push([island.id, island.position, side, index])
            }))
        }
        return items
    }

    function changes(before: var, after: var): var {
        const a = instances(before)
        const b = instances(after)
        const diff = []
        for (const id of new Set([...Object.keys(a), ...Object.keys(b)])) {
            if (!a[id] || !b[id]) {
                diff.push({id, action: a[id] ? "Removed" : "Added"})
            } else if (!sameSettings(a[id], b[id])) {
                const old = a[id].spec.settings ?? {}
                const next = b[id].spec.settings ?? {}
                const settings = []
                for (const key of new Set([...Object.keys(old), ...Object.keys(next)])) {
                    if (old[key] !== next[key]) settings.push({key, before: old[key], after: next[key]})
                }
                diff.push({id, action: "Updated", settings})
            }
        }
        return diff
    }

    property string changedFile: ""
    function previewEvent(message: string) {
        if (preview) console.log("PLEAT_PREVIEW " + Qt.formatTime(new Date(), "hh:mm:ss") + "   " + message)
    }

    function componentStatus(path: string, status: int) {
        if (!preview || !path) return
        const file = path.split("?")[0].split("/").pop()
        const version = file + ", revision " + revision
        if (status === Loader.Error) previewEvent("Could not load " + version)
        if (status === Loader.Ready) previewEvent("Loaded " + version)
    }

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
        let rejection = null
        try {
            const next = JSON.parse(text)
            if (next.error) {
                // Track new dependencies too, so adding a missing widget repairs the layout.
                const union = Array.from(new Set([...snapshot.watch, ...next.watch]))
                if (JSON.stringify(paths) !== JSON.stringify(union)) paths = union
                if (next.rejected) {
                    rejection = next.rejected
                    rejection.accepted = instances(config)[rejection.instance]?.spec.settings?.[rejection.key]
                }
                throw Error(next.error)
            }
            if (!next.config) throw Error("Missing configuration")
            const recovery = Boolean(error)
            error = ""
            if (JSON.stringify(paths) !== JSON.stringify(next.watch)) paths = next.watch
            // Creating a state directory can move a watch closer to a missing
            // theme file without changing any of the resolved settings.
            if (next.path !== snapshot.path) bundled = false
            if (next.path === snapshot.path && sameSettings(snapshot.config, next.config)) {
                snapshot.watch = next.watch
                if (recovery) previewEvent("Recovered " + changedFile + ", revision " + revision)
                finish("unchanged")
                return
            }
            const diff = pending ? changes(config, next.config) : null
            // Assigning the snapshot can finish a Loader synchronously. Only
            // the loader can confirm a component, including a lazy popup.
            revision++
            if (preview) {
                const action = changedFile.endsWith(".qml") ? "Changed " : recovery ? "Recovered " : "Accepted "
                previewEvent(action + (changedFile || "definition") + ", revision " + revision)
            }
            snapshot = next
            finish("applied", diff)
        } catch (failure) {
            error = String(failure)
            finish("rejected", rejection)
            if (preview) {
                previewEvent("Rejected " + (changedFile || "definition") + "  " + error)
                previewEvent("Still showing revision " + revision)
            } else console.warn("Pleat kept its previous configuration:", error)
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
                if (root.preview && !root.paths.some(p => p.startsWith(modelData + "/")))
                    root.changedFile = modelData.split("/").pop()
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
            if (root.preview) {
                const overrides = JSON.parse(Quickshell.env("PLEAT_PREVIEW_OVERRIDES") || "[]")
                return [pleat, "widget", "check", root.snapshot.path, "--json"].concat(
                    overrides.map(setting => "--set=" + setting))
            }
            return [pleat, "check", "--json", "--runtime-report"].concat(root.bundled ? [] : ["--config", root.snapshot.path])
        }
        stdout: StdioCollector { onStreamFinished: root.receive(text) }
    }
}

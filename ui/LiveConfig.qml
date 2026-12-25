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
    property string diagnostic: ""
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
        if (pending) finish(pending, "superseded")
        pending = session + "/" + (++sequence)
        reload()
        return pending
    }

    function result(id: string): string {
        if (!id.startsWith(session + "/")) return '{"state":"restarted"}'
        if (pending === id) return '{"state":"pending"}'
        return completed.find(r => r.id === id)?.data ?? '{"state":"expired"}'
    }

    function finish(id, state, details = null, path = snapshot.path) {
        if (!id || id !== pending) return
        const data = JSON.stringify({state, revision, profile: config.profile ?? "base",
            path, error: diagnostic || error, details})
        completed.push({id, data})
        if (completed.length > 32) completed.shift()
        pending = ""
    }

    // Keep numbers in the exact form Rust supplied. Text and booleans
    // can be encoded here, including for older launch snapshots.
    function literals(spec: var, numbers: var): var {
        const values = Object.create(null)
        for (const [key, value] of Object.entries(spec.settings ?? {})) {
            const exact = typeof value === "number" ? numbers?.[key] : undefined
            values[key] = exact ?? JSON.stringify(value)
        }
        return values
    }

    function instances(saved: var): var {
        const items = Object.create(null)
        if (saved.instances) {
            for (const [id, entry] of Object.entries(saved.instances)) {
                const [group, index] = entry.provider
                const spec = saved.config[group][index]
                items[id] = {spec, values: literals(spec, entry.numbers),
                    definition: entry.definition, placements: entry.placements}
            }
        } else {
            // A shell hot reload can inherit a launch from before the index existed.
            for (const spec of saved.config.widgets.concat(saved.config.auxiliary ?? []))
                items[spec.id] = {spec, values: literals(spec, null)}
        }
        return items
    }

    function changes(before: var, after: var): var {
        const a = instances(before)
        const b = instances(after)
        const indexed = before.instances && after.instances
        const diff = []
        for (const id of new Set([...Object.keys(a), ...Object.keys(b)])) {
            if (!a[id] || !b[id]) {
                diff.push({id, action: a[id] ? "Removed" : "Added"})
            } else if (!(indexed ? sameSettings(a[id], b[id]) : sameSettings(a[id].spec, b[id].spec))) {
                const old = a[id].values
                const next = b[id].values
                const settings = []
                for (const key of new Set([...Object.keys(old), ...Object.keys(next)])) {
                    if (old[key] !== next[key]) settings.push({key, beforeJson: old[key], afterJson: next[key]})
                }
                diff.push({id, action: "Updated", settings})
            }
        }
        return diff
    }

    property var changesQueued: []
    readonly property PreviewFeedback feedback: PreviewFeedback {
        snapshot: root.snapshot
        revision: root.revision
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

    function failed(id, message) {
        error = message
        diagnostic = ""
        finish(id, "failed")
        if (preview) feedback.send("failed", {diagnostic: error})
        else console.warn("Pleat kept its previous configuration:", error)
    }

    function receive(id, text, files) {
        // Never let the next save answer a request for a discarded attempt.
        if (debounce.running) {
            if (preview) changesQueued = Array.from(new Set([...files, ...changesQueued]))
            finish(id, "superseded")
            return
        }
        diagnostic = ""
        try {
            const next = JSON.parse(text)
            if (next.error) {
                // Track new dependencies too, so adding a missing widget repairs the layout.
                const union = Array.from(new Set([...snapshot.watch, ...next.watch]))
                if (JSON.stringify(paths) !== JSON.stringify(union)) paths = union
                const rejection = next.rejected ?? null
                if (rejection) {
                    const accepted = instances(snapshot)[rejection.instance]
                    rejection.acceptedJson = accepted?.values[rejection.key]
                    if (accepted && !rejection.specJson)
                        rejection.acceptedSpecJson = snapshot.declarations?.[accepted.definition]?.[rejection.key]
                }
                error = String(Error(next.error))
                diagnostic = next.diagnostic ?? ""
                finish(id, "rejected", rejection, next.path)
                if (preview) feedback.send("rejected", {files, diagnostic: diagnostic || error, excerpt: next.excerpt})
                else console.warn("Pleat kept its previous configuration:", error)
                return
            }
            if (!next.config || !Array.isArray(next.watch)) throw Error("Missing configuration")
            const recovery = Boolean(error)
            error = ""
            if (JSON.stringify(paths) !== JSON.stringify(next.watch)) paths = next.watch
            // Creating a state directory can move a watch closer to a missing
            // theme file without changing any of the resolved settings.
            if (next.path !== snapshot.path) bundled = false
            if (next.path === snapshot.path && sameSettings(snapshot.config, next.config)
                    && (!snapshot.instances || sameSettings(snapshot.instances, next.instances))) {
                snapshot.watch = next.watch
                snapshot.instances = next.instances
                snapshot.declarations = next.declarations
                if (preview) feedback.accepted(files, recovery, false)
                finish(id, "unchanged")
                return
            }
            const diff = id ? changes(snapshot, next) : null
            revision++
            snapshot = next
            if (preview) feedback.accepted(files, recovery, true)
            finish(id, "applied", diff)
        } catch (failure) {
            failed(id, String(failure))
        }
    }

    property Instantiator watchers: Instantiator {
        model: root.paths
        delegate: FileView {
            required property string modelData
            path: modelData
            // The validator reads the layout. Watches also cover binary helpers and images.
            preload: false
            printErrors: false
            watchChanges: true
            onFileChanged: {
                // The name is published after the palette directory swap. The
                // new colors are complete, and the old file watch is obsolete.
                if (modelData.endsWith("/omarchy/current/theme.name")) {
                    root.refreshWatches = true
                    root.themeReady = true
                } else if (root.paths.some(p => p.startsWith(modelData + "/"))) root.refreshWatches = true
                else if (root.preview && !root.changesQueued.includes(modelData))
                    root.changesQueued.push(modelData)
                root.reload()
            }
        }
    }
    property bool themeReady: false
    property Timer debounce: Timer {
        interval: root.themeReady ? 0 : 120
        onTriggered: {
            root.themeReady = false
            // A directory swap leaves the old files watched at unchanged paths.
            if (root.refreshWatches) {
                root.watchers.active = false
                root.watchers.active = true
                root.refreshWatches = false
            }
            if (checker.attempt) restart()
            else checker.begin(root.pending)
        }
    }
    property Process validator: Process {
        id: checker
        command: {
            const pleat = Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat"
            if (root.preview) {
                const args = JSON.parse(Quickshell.env("PLEAT_PREVIEW_ARGS") || "[]")
                return [pleat, "widget", "check", root.snapshot.path, "--json", "--runtime-report", ...args]
            }
            return [pleat, "check", "--json", "--runtime-report"].concat(root.bundled ? [] : ["--config", root.snapshot.path])
        }
        // A failed start emits runningChanged(false) without output or exited.
        // An empty request ID belongs to the file watcher.
        property var attempt: null
        function begin(id: string): void {
            attempt = {id, started: false, files: root.changesQueued}
            if (root.preview) root.changesQueued = []
            running = true
        }
        onStarted: attempt.started = true
        onRunningChanged: {
            if (!running && attempt && !attempt.started) {
                const id = attempt.id
                attempt = null
                root.failed(id, "Could not start the layout validator at " + command[0])
            }
        }
        stdout: StdioCollector { id: output }
        onExited: (code, status) => {
            const {id, files} = attempt
            attempt = null
            if (status !== 0 || code > 1)
                root.failed(id, "Layout validator exited unexpectedly (code " + code + ")")
            else
                root.receive(id, output.text, files)
        }
    }
}

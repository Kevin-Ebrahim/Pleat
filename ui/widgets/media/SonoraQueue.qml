pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "MediaText.js" as MediaText

QtObject {
    id: root
    required property var player
    property var confirmed: []
    property var preview: null
    readonly property var rows: preview ?? confirmed
    function isConfirmed(snapshot) { return snapshot === confirmed }
    property bool available: false
    property bool truncated: false
    property string error: ""
    property bool stale: false
    property var pendingRemovals: []
    readonly property int removing: writing ? 0 : pendingRemovals.length
    property bool writing: false
    readonly property bool hasIds: rows.length > 0 && rows.every(row => !!row.uid)
    readonly property bool canRemove: hasIds && !!player && !stale && !writing
    // Sonora move positions refer to the full queue until removals are committed.
    readonly property bool editable: canRemove && !removing

    onPlayerChanged: {
        undo()
        confirmed = []
        writing = false
        available = stale = truncated = false
        error = ""
    }

    function refresh() {
        if (!player || write.running || pendingRemovals.length) return
        if (read.running) {
            read.again = true
            return
        }
        read.owner = player
        read.again = false
        read.running = true
    }

    // The view supplies the occurrence it interacted with, even if a refresh
    // replaced that index while a swipe was animating.
    function destination(action, target) {
        if (action === "play_next") return 0
        if (action === "play_last" && !truncated) return rows.length - 1
        return action === "move" ? target : -1
    }
    function canEdit(action, index, target) {
        if (!rows[index] || !canRemove) return false
        if (action === "remove") return true
        const to = destination(action, target)
        return editable && !!rows[to] && to !== index
    }
    function edit(action, index, uid, target) {
        if (!canEdit(action, index, target) || rows[index].uid !== uid) return false
        if (action === "remove") {
            pendingRemovals = pendingRemovals.concat(uid)
            preview = rows.filter(row => row.uid !== uid)
            error = ""
            grace.restart()
        } else {
            const to = destination(action, target)
            const next = rows.slice()
            const entry = next.splice(index, 1)[0]
            next.splice(to, 0, entry)
            preview = next
            // Sonora numbers gaps before the moving occurrence is taken out.
            submit(["move", uid, String(to > index ? to + 1 : to)])
        }
        return true
    }

    function undo() {
        grace.stop()
        preview = null
        pendingRemovals = []
    }
    property Timer grace: Timer {
        interval: 3500
        onTriggered: root.removeNext()
    }
    function removeNext() {
        if (!player || !pendingRemovals.length) return
        const uid = pendingRemovals[0]
        pendingRemovals = pendingRemovals.slice(1)
        submit(["remove", uid])
    }
    function submit(args) {
        if (!writing) error = ""
        writing = true
        if (read.running) read.again = true
        write.owner = player
        write.command = ["timeout", "-k", "1", "5", "sonora", "queue"].concat(args)
        write.running = true
    }
    property Process writeProcess: Process {
        id: write
        property var owner
        onExited: code => {
            if (owner === root.player && code !== 0) root.error = "Queue change failed"
            if (owner === root.player && root.pendingRemovals.length) Qt.callLater(root.removeNext)
            else if (root.player) Qt.callLater(root.refresh)
            else root.writing = false
        }
    }
    property Process readProcess: Process {
        id: read
        property var owner
        property bool again: false
        command: ["timeout", "-k", "1", "4",
            Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "sonora-queue"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (again) {
                Qt.callLater(root.refresh)
                return
            }
            if (!root.player || owner !== root.player || write.running || root.removing) return
            // Keep a failed edit visible through its verification read.
            const verifying = root.writing
            root.writing = false
            try {
                const data = code === 0 ? JSON.parse(output.text) : null
                if (!Array.isArray(data?.upcoming)) throw new Error()
                const entries = data.upcoming.map(row => {
                    const t = row.track
                    return {
                        uid: typeof row.uid === "string" ? row.uid : "",
                        title: MediaText.clean(t.title) || "Untitled",
                        artist: (t.artists ?? []).map(MediaText.clean).filter(Boolean).join(", "),
                        duration: Number(t.duration) || 0,
                        art: /^(file:\/\/\/|https:\/\/)/i.test(t.cover) ? t.cover : "",
                        cachedArt: row.cachedCover ?? ""
                    }
                })
                root.confirmed = JSON.stringify(entries) === JSON.stringify(root.rows) ? root.rows : entries
                // Sonora also sets truncated when only the history exceeds its limit.
                root.truncated = !!data.truncated && entries.length === 100
                if (!verifying) root.error = ""
                root.available = true
                root.stale = false
            } catch (_) {
                root.stale = true
            }
            root.preview = null
        }
    }
}

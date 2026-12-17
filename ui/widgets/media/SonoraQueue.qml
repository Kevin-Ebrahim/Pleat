pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

QtObject {
    id: root
    required property var player
    property var confirmed: []
    property var preview: null
    readonly property var rows: preview ?? confirmed
    property bool available: false
    property bool truncated: false
    property string error: ""
    property bool stale: false
    property string removing: ""
    property bool writing: false
    readonly property bool hasIds: rows.length > 0 && rows.every(row => !!row.uid)
    readonly property bool editable: hasIds && !!player && !stale && !writing && !removing

    onPlayerChanged: {
        undo()
        confirmed = []
        writing = false
        available = stale = truncated = false
        error = ""
    }

    function clean(value) {
        return typeof value === "string" ? value.trim().replace(/\s+/g, " ") : ""
    }

    function refresh() {
        if (!player || write.running || removing) return
        if (read.running) {
            read.again = true
            return
        }
        read.owner = player
        read.again = false
        read.running = true
    }

    function move(from, to) {
        if (!editable || !rows[from] || !rows[to] || from === to) return
        const next = rows.slice()
        const entry = next.splice(from, 1)[0]
        next.splice(to, 0, entry)
        preview = next
        // Sonora numbers gaps before the moving occurrence is taken out.
        submit(["move", entry.uid, String(to > from ? to + 1 : to)])
    }

    function remove(index) {
        if (!editable || !rows[index]) return
        removing = rows[index].uid
        preview = rows.filter(row => row.uid !== removing)
        error = ""
        grace.restart()
    }
    function undo() {
        grace.stop()
        preview = null
        removing = ""
    }
    property Timer grace: Timer {
        interval: 3500
        onTriggered: {
            const uid = root.removing
            root.removing = ""
            if (uid && root.player) root.submit(["remove", uid])
        }
    }
    function submit(args) {
        error = ""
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
            if (!root.player) root.writing = false
            else Qt.callLater(root.refresh)
        }
    }
    property Process readProcess: Process {
        id: read
        property var owner
        property bool again: false
        command: ["timeout", "-k", "1", "4", "sonora", "queue", "--json"]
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
                        title: root.clean(t.title) || "Untitled",
                        artist: (t.artists ?? []).map(root.clean).filter(Boolean).join(", "),
                        duration: Number(t.duration) || 0,
                        art: /^(file:\/\/\/|https:\/\/)/i.test(t.cover) ? t.cover : ""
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

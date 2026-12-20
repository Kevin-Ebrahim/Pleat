pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io

// The window, the accepted definition and its loaders finish independently.
// Popups stay lazy. Only an eager activity can hold up initial readiness.
QtObject {
    id: root
    required property var snapshot
    required property int revision
    readonly property string address: Quickshell.env("PLEAT_WIDGET_PREVIEW") === "1"
        ? Quickshell.env("PLEAT_PREVIEW_SOCKET") || "" : ""
    property var pending: []
    property int sequence: 0
    signal verified(int attempt, bool current)

    function verify(url: string): int {
        const attempt = ++sequence
        send("verify", {attempt, url})
        return attempt
    }

    readonly property Socket socket: Socket {
        path: root.address
        connected: path !== ""
        onConnectedChanged: if (connected) root.flushEvents()
        parser: SplitParser {
            onRead: data => {
                const reply = JSON.parse(data)
                root.verified(reply.attempt, reply.current)
            }
        }
        onError: error => console.warn("Preview feedback socket error", error)
    }

    function flushEvents() {
        if (!socket?.connected || !pending.length) return
        socket.write(pending.join(""))
        socket.flush()
        pending = []
    }

    property bool windowReady: false
    property bool announced: false
    property string loadedActivity: ""

    function send(event: string, data = {}) {
        if (!address) return
        const header = {event, revision, time: Qt.formatTime(new Date(), "hh:mm:ss")}
        pending.push(JSON.stringify(Object.assign(header, data)) + "\n")
        flushEvents()
    }

    function confirm() {
        if (announced || !windowReady) return
        if (snapshot.activity && snapshot.activity !== loadedActivity) return
        announced = true
        send("ready")
    }

    function accepted(files, recovered, changed) {
        if (changed || recovered || files.length)
            send("accepted", {files, recovered, changed})
        confirm()
    }

    function component(role: string, path: string, loaded: bool, reason = null) {
        if (!path || !address) return
        // A synchronous loader can finish inside the snapshot assignment.
        // Publish its result after acceptance, only for that versioned file.
        const current = revision
        Qt.callLater(() => {
            if (revision !== current || snapshot[role] !== path) return
            if (role === "activity") loadedActivity = loaded ? path : ""
            const file = decodeURIComponent(path.split("?")[0].split("/").pop())
            send(loaded ? "loaded" : "loadFailed", {file, reason, url: path})
            confirm()
        })
    }
}

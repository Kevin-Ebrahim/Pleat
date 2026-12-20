pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

// The window, the accepted definition and its loaders finish independently.
// Popups stay lazy. Only an eager activity can hold up initial readiness.
QtObject {
    required property var snapshot
    required property int revision
    readonly property string channel: Quickshell.env("PLEAT_PREVIEW_CHANNEL") || ""
    property bool windowReady: false
    property bool announced: false
    property string loadedActivity: ""

    function send(event: string, data = {}) {
        if (!channel) return
        const header = {event, revision, time: Qt.formatTime(new Date(), "hh:mm:ss")}
        console.log(channel + JSON.stringify(Object.assign(header, data)))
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
        if (!path || !channel) return
        // A synchronous loader can finish inside the snapshot assignment.
        // Publish its result after acceptance, only for that versioned file.
        const current = revision
        Qt.callLater(() => {
            if (revision !== current || snapshot[role] !== path) return
            if (role === "activity") loadedActivity = loaded ? path : ""
            const file = decodeURIComponent(path.split("?")[0].split("/").pop())
            send(loaded ? "loaded" : "loadFailed", {file, reason})
            confirm()
        })
    }
}

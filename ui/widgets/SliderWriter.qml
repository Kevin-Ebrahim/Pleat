import QtQuick

// Keep the latest absolute target visible until its confirmation read.
Timer {
    required property bool busy
    property var queued: null
    property var sent: null
    readonly property var preview: queued ?? sent
    readonly property bool pending: queued !== null
    readonly property bool superseded: sent !== null && pending
    signal write(real target)

    interval: 45
    function submit(target) {
        // Returning to a sent target is a new request until the device confirms it.
        queued = target
        if (!busy) start()
    }
    onTriggered: {
        if (busy || !pending) return
        sent = queued
        queued = null
        write(sent)
    }

    onBusyChanged: if (!busy && pending) start()

    function clear() {
        stop()
        sent = null
        queued = null
    }
}

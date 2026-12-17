import QtQuick

// Keep the latest absolute target visible until its confirmation read.
Timer {
    required property bool busy
    property var preview: null
    property var sent: null
    readonly property bool pending: preview !== null && preview !== sent
    readonly property bool superseded: sent !== null && pending
    signal write(real target)

    interval: 45
    function submit(target) {
        preview = target
        if (!busy) start()
    }
    onTriggered: {
        if (busy || !pending) return
        sent = preview
        write(sent)
    }

    onBusyChanged: if (!busy && pending) start()

    function clear() {
        stop()
        preview = null
        sent = null
    }
}

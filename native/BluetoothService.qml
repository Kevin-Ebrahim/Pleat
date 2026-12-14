pragma Singleton
import QtQuick
import Quickshell.Bluetooth
import Quickshell.Io

QtObject {
    id: root
    // Quickshell 0.3.2 initialises Bluetooth only once. Defer that first
    // access until BlueZ owns its bus name, even when it starts after login.
    property var backend: null
    property Process waitForBluez: Process {
        command: ["gdbus", "wait", "--system", "org.bluez"]
        running: true
        onExited: code => { if (code === 0) root.backend = Bluetooth }
    }

    // All panels use the same D-Bus connection. Keep the request alive
    // across panel teardown so a late StartDiscovery can still be stopped.
    property var scanner: null
    property var owner: null
    readonly property bool busy: !!owner || startup.running
    function start(panel) {
        if (busy || !panel.adapter || panel.adapter.discovering) return
        owner = panel
        scanner = panel.adapter
        deadline.restart()
        startup.restart()
        scanner.discovering = true
    }
    function stop(panel) {
        if (panel !== owner) return
        owner = null
        // Quickshell ignores StopDiscovery before Discovering becomes true.
        // Keep listening even after both timers expire. A rejected request
        // emits no signal, so allow a retry once the startup timer expires.
        if (scanner?.discovering) release()
    }
    function release() {
        const radio = scanner
        scanner = null
        owner = null
        startup.stop()
        deadline.stop()
        if (radio?.discovering) radio.discovering = false
    }
    property Connections updates: Connections {
        target: root.scanner
        function onDiscoveringChanged() {
            if (!root.owner || !root.scanner?.discovering) root.release()
            else root.startup.stop()
        }
    }
    property Timer startup: Timer {
        interval: 4000
        onTriggered: {
            if (root.owner) root.owner.stateSource.error = "Scan failed"
            root.stop(root.owner)
        }
    }
    property Timer deadline: Timer {
        interval: 20000
        onTriggered: root.stop(root.owner)
    }
}

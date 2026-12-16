pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."

Column {
    id: root
    required property string device
    required property var info
    required property var tones
    required property color accent
    property real graphOpacity: 1
    property real metricsOpacity: 1
    spacing: 8

    // UPower records history on individual packs, not its aggregate display device.
    readonly property string path: /^[A-Za-z0-9_]+$/.test(device)
        ? "/org/freedesktop/UPower/devices/battery_" + device : ""
    property int cycles: -1
    property var samples: []
    property bool historyAvailable: false
    property bool historyPending: false
    property real now: Date.now() / 1000
    onPathChanged: {
        samples = []
        historyAvailable = false
        historyPending = !!path
        cycles = -1
        if (path) Qt.callLater(load)
    }
    function load() {
        if (!path || !enabled) return
        history.running = true
        count.running = true
    }

    function readData(output) {
        try { return JSON.parse(output).data }
        catch (error) { return null }
    }

    Process {
        id: history
        command: ["busctl", "--system", "--timeout=3", "--json=short", "call",
                  "org.freedesktop.UPower", root.path, "org.freedesktop.UPower.Device",
                  "GetHistory", "suu", "charge", "604800", "10080"]
        stdout: StdioCollector { id: levels }
        onExited: code => {
            const points = code === 0 ? root.readData(levels.text)?.[0] : null
            const valid = Array.isArray(points)
            if (valid) root.historyAvailable = true
            root.historyPending = false
            if (!valid) return
            root.now = Date.now() / 1000
            // An unknown state with a zero value can mark a gap in the history.
            root.samples = points.filter(p =>
                Array.isArray(p) && Number.isFinite(p[0]) && Number.isFinite(p[1])
                && p[1] >= 0 && p[1] <= 100 && !(p[1] === 0 && p[2] === 0)
            ).sort((a, b) => a[0] - b[0])
        }
    }
    Process {
        id: count
        command: ["busctl", "--system", "--timeout=3", "--json=short", "get-property",
                  "org.freedesktop.UPower", root.path, "org.freedesktop.UPower.Device", "ChargeCycles"]
        stdout: StdioCollector { id: counter }
        onExited: code => {
            const value = code === 0 ? root.readData(counter.text) : null
            root.cycles = Number.isInteger(value) ? value : -1
        }
    }
    Timer {
        interval: 60000
        running: root.enabled && root.visible && !!root.path
        repeat: true
        onTriggered: history.running = true
    }
    BatteryGraph {
        visible: !!root.path
        available: root.historyAvailable
        loading: root.historyPending
        width: parent.width
        opacity: root.graphOpacity
        samples: root.samples
        now: root.now
        percent: root.info.percent
        tones: root.tones
        accent: root.accent
    }
    component Metric: Item {
        required property string label
        required property string value
        width: root.width
        height: 17
        opacity: root.metricsOpacity
        Text {
            text: parent.label
            font.family: root.tones.family
            font.pixelSize: root.width < 265 ? 11 : 12
            color: root.tones.muted
        }
        Text {
            anchors.right: parent.right
            text: parent.value
            font.family: root.tones.family
            font.pixelSize: root.width < 265 ? 11 : 12
            color: root.tones.ink
        }
    }
    Metric {
        visible: root.info.capacity > 0
        label: "Energy"
        value: root.info.energy.toFixed(1) + " / " + root.info.capacity.toFixed(1) + " Wh"
    }
    Metric {
        visible: root.info.health !== null
        label: "Battery health"
        value: root.info.health + "%"
    }
    Metric {
        visible: root.cycles >= 0
        label: "Charge cycles"
        value: String(root.cycles)
    }
}

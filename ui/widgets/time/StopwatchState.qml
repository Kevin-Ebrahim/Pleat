pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."
import "Duration.js" as Duration

WidgetState {
    id: root
    property TimeStore store: TimeStore { spec: root.spec }
    property ElapsedTimer clock: ElapsedTimer {}
    property bool running: false
    property double base: 0
    property double seconds: 0
    property var laps: []
    onBaseChanged: seconds = Math.floor(base / 1000)
    active: running || base > 0
    suffix: active ? Duration.clock(seconds, true) : ""
    activityText: active ? Duration.clock(seconds) : ""
    activityShortcut: ActivityShortcut {
        label: root.running ? "Record lap" : "Resume stopwatch"
        text: root.running ? "Lap" : "Run"
        icon: root.running ? "󰈿" : "󰐊"
        fallback: root.running ? "L" : "▶"
        enabled: root.activityActive
        onActivated: root.running ? root.lap() : root.toggle()
    }
    data: ({running, laps: laps.length})
    compactPanel: panel
    panel: Component { StopwatchPanel { watch: root } }

    // Use monotonic time within a session and wall time only across restarts.
    Component.onCompleted: {
        const saved = store.load(null)
        if (!saved) return
        laps = saved.laps
        base = saved.elapsed + (saved.started ? Math.max(0, Date.now() - saved.started) : 0)
        clock.restart()
        running = !!saved.started
    }
    function save(elapsed = base) {
        store.save({elapsed, started: running ? Date.now() : 0, laps})
    }
    function read() { return running ? base + clock.elapsedMs() : base }
    function toggle() {
        base = read()
        clock.restart()
        running = !running
        save()
    }
    function lap() {
        if (!running) return
        const elapsed = read()
        laps = [...laps, elapsed]
        save(elapsed)
    }
    function reset() {
        if (running) return
        base = 0
        laps = []
        save()
    }
    property Timer ticker: Timer {
        running: root.running
        repeat: true
        interval: 250
        onTriggered: root.seconds = Math.floor(root.read() / 1000)
    }
}

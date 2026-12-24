pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."
import "Duration.js" as Duration

WidgetState {
    id: root
    property WidgetStore store: WidgetStore { spec: root.spec }
    property int preset: 1500
    property double total: 0
    property double deadline: 0
    onDeadlineChanged: tick()
    property double remaining: 0
    readonly property bool running: deadline > 0
    readonly property string countdown: Duration.clock(Math.ceil(remaining / 1000), total >= 3600000)
    active: total > 0 || finished.running
    highlighted: running || finished.running
    iconColor: finished.running ? completionColor : null
    completionColor: spec.active_color ?? Style.warm
    activityActive: total > 0
    activityText: countdown
    activityShortcut: PauseShortcut {
        running: root.running
        subject: "timer"
        enabled: root.activityActive
        onActivated: root.toggle()
    }
    suffix: active ? countdown : ""
    data: ({running, remaining: Math.ceil(remaining / 1000)})
    compactPanel: panel
    panel: Component { TimerPanel { timer: root } }

    Component.onCompleted: restore(store.load(null))
    property var committed: null
    function restore(saved) {
        if (saved !== null && !["preset", "total", "deadline", "remaining"].every(
                key => Number.isFinite(saved[key]) && saved[key] >= 0)) saved = null
        committed = saved
        preset = saved?.preset ?? 1500
        remaining = saved?.remaining ?? 0
        total = saved?.total ?? 0
        deadline = saved?.deadline ?? 0
    }

    // Keep consecutive clicks in order while the launcher checks the
    // saved session and replaces it under the same lock.
    property var writes: []
    function save(expired = false) {
        writes.push({session: {preset, total, deadline, remaining}, expired})
        if (writes.length === 1) commit()
    }
    function commit() {
        writer.exec([Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat",
                     "save-timer", spec.id, JSON.stringify(committed), JSON.stringify(writes[0].session)])
    }
    property Process writer: Process {
        stdout: StdioCollector { id: result }
        onExited: code => {
            const change = root.writes.shift()
            if (code !== 0) {
                root.writes = []
                if (code === 2 && result.text) root.restore(JSON.parse(result.text))
                else console.warn("Could not save timer", root.spec.id)
                return
            }
            root.committed = change.session
            if (change.expired) root.announce()
            if (root.writes.length) Qt.callLater(root.commit)
        }
    }

    function start() {
        if (running || (!total && !preset)) return
        finished.stop()
        if (!total) total = remaining = preset * 1000
        deadline = Date.now() + remaining
        save()
    }
    function toggle() {
        if (!total) return
        if (!running) return start()
        tick()
        if (!total) return
        deadline = 0
        save()
    }
    function cancel() {
        deadline = remaining = total = 0
        save()
    }
    function extend() {
        tick()
        if (!total) return
        total += 60000
        remaining += 60000
        if (running) deadline += 60000
        save()
    }

    function remainingAt(now) {
        return Math.max(0, deadline - now)
    }

    function tick() {
        if (!deadline) return
        remaining = remainingAt(Date.now())
        if (remaining > 0) return
        deadline = remaining = total = 0
        save(true)
    }

    function announce() {
        if (!total) finished.restart()
        // An overdue timer can finish during construction, before the island
        // has connected to this provider.
        Qt.callLater(() => { if (!root.activityActive) root.activityCompleted(root.title + " finished") })
        Quickshell.execDetached(["notify-send", "--app-name=Pleat", "Timer finished", "Time’s up"])
    }
    property Timer ticker: Timer {
        // Align each wake-up to the deadline, including after pause or restore.
        interval: root.remaining % 1000 || 1000
        repeat: true
        running: root.running
        onTriggered: root.tick()
    }
    property Timer flash: Timer { id: finished; interval: 1800 }
}

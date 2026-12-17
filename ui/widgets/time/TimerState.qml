pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."
import "Duration.js" as Duration

WidgetState {
    id: root
    property TimeStore store: TimeStore { spec: root.spec }
    property int preset: 1500
    property double total: 0
    property double deadline: 0
    onDeadlineChanged: tick()
    property double remaining: 0
    readonly property bool running: deadline > 0
    readonly property string countdown: Duration.clock(Math.ceil(remaining / 1000), total >= 3600000)
    active: total > 0 || finished.running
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

    Component.onCompleted: {
        const saved = store.load(null)
        if (!saved) return
        preset = saved.preset
        remaining = saved.remaining
        total = saved.total
        deadline = saved.deadline
    }
    function save() { store.save({preset, total, deadline, remaining}) }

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
        finished.restart()
        cancel()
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

import QtQuick
import Quickshell.Io

QtObject {
    id: root
    required property bool keyboard
    property string name: ""
    property int maximum: 0
    property int level: 0
    property int preview: -1
    property int sent: -1
    property var pending: []
    property bool failed: false
    readonly property bool available: maximum > 0
    readonly property int minimum: keyboard ? 0 : Math.max(1, Math.round(maximum / 100))
    readonly property int value: preview >= 0 ? preview : level
    readonly property int percent: available ? Math.round(value * 100 / maximum) : 0
    readonly property int confirmedPercent: available ? Math.round(level * 100 / maximum) : 0
    property int lastLit: 0
    readonly property bool settled: !writer.running && !flush.running && preview < 0 && !pending.length
    signal refresh()
    property bool automaticWrite: false
    signal adjusted()
    signal manualInput()

    function toggle() {
        setLevel(value > 0 ? 0 : lastLit || maximum)
    }

    function observe(device) {
        if (name !== (device?.name ?? "") || maximum !== (device?.maximum ?? 0)) {
            flush.stop()
            pending = []
            preview = -1
            sent = -1
            failed = false
            name = device?.name ?? ""
            maximum = device?.maximum ?? 0
            level = device?.level ?? 0
            lastLit = level
            return
        }
        if (writer.running || flush.running) return
        if (level !== device?.level) failed = false
        level = device?.level ?? 0
        if (level > 0) lastLit = level
        if (preview >= 0) {
            failed = preview !== level
            if (!failed && !automaticWrite) adjusted()
        }
        preview = -1
        if (pending.length) {
            // Clamp each direction separately so a reversal at a limit still moves.
            let target = level
            for (const input of pending) target = input.level ?? stepped(target, input.steps, input.fine)
            pending = []
            if (target !== level) setLevel(target)
        }
    }

    function clamp(raw) {
        return Math.max(minimum, Math.min(maximum, Math.round(raw)))
    }

    function setLevel(raw, automatic = false) {
        if (!available || !Number.isFinite(raw)) return
        if (!automatic) manualInput()
        pending = []
        const target = clamp(raw)
        failed = false
        if (target === value) {
            // A slider or preset can match the cached level after a hardware change.
            if (preview < 0) {
                pending = [{level: target}]
                refresh()
            }
            return
        }
        automaticWrite = automatic
        preview = target
        if (!writer.running) flush.start()
    }

    function nudge(steps, fine = false) {
        if (!available || !steps) return
        manualInput()
        if (preview >= 0) {
            setLevel(stepped(preview, steps, fine))
            return
        }
        // Hardware keys may have changed either light since the last poll.
        pending.push({steps, fine})
        if (pending.length === 1) refresh()
    }

    function stepped(next, steps, fine) {
        if (steps < 0 && next <= minimum) return next
        // Match Omarchy's finer display steps at the dim end.
        const direction = Math.sign(steps)
        for (let i = 0; i < Math.abs(steps); ++i) {
            const dim = direction > 0 ? next < maximum * 0.05 : next <= maximum * 0.05
            const step = Math.max(1, Math.round(maximum * (fine ? 0.01 : keyboard ? 0.1 : dim ? 0.01 : 0.05)))
            next += direction * step
            if (next <= minimum || next >= maximum) break
        }
        return clamp(next)
    }

    // Serialize writes per device. A drag only needs its latest target.
    property Timer flush: Timer {
        interval: 45
        onTriggered: {
            root.sent = root.preview
            root.writer.exec(["timeout", "-k", "1", "3", "brightnessctl",
                              "-c", root.keyboard ? "leds" : "backlight",
                              "-d", root.name, "set", String(root.sent)])
        }
    }
    property Process writer: Process {
        onExited: code => {
            if (root.preview >= 0 && root.preview !== root.sent) root.flush.start()
            else {
                if (code !== 0 && root.preview >= 0) {
                    root.failed = true
                    root.preview = -1
                }
                root.refresh()
            }
        }
    }
}

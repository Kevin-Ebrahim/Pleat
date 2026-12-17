import QtQuick
import Quickshell.Io
import "../.."

QtObject {
    id: root
    required property bool keyboard
    property string name: ""
    property int maximum: 0
    property int level: 0
    property var pending: []
    property bool failed: false
    readonly property bool available: maximum > 0
    readonly property int minimum: keyboard ? 0 : Math.max(1, Math.round(maximum / 100))
    readonly property int value: writes.preview ?? level
    readonly property int percent: available ? Math.round(value * 100 / maximum) : 0
    readonly property int confirmedPercent: available ? Math.round(level * 100 / maximum) : 0
    property int lastLit: 0
    readonly property bool settled: !writer.running && writes.preview === null && !pending.length
    signal refresh()
    property bool reportAdjustment: false
    signal adjusted()
    signal manualInput()

    function toggle() {
        setLevel(value > 0 ? 0 : lastLit || maximum)
    }

    function observe(device) {
        if (name !== (device?.name ?? "") || maximum !== (device?.maximum ?? 0)) {
            writes.clear()
            pending = []
            failed = false
            name = device?.name ?? ""
            maximum = device?.maximum ?? 0
            level = device?.level ?? 0
            lastLit = level
            return
        }
        if (writer.running || writes.pending) return
        if (level !== device?.level) failed = false
        level = device?.level ?? 0
        if (level > 0) lastLit = level
        if (writes.preview !== null) {
            failed = writes.preview !== level
            if (!failed && reportAdjustment) adjusted()
        }
        writes.clear()
        if (pending.length) {
            // Clamp each direction separately so a reversal at a limit still moves.
            let target = level
            for (const input of pending) target = input.level ?? stepped(target, input.steps, input.fine)
            const source = pending[pending.length - 1].source
            pending = []
            if (target !== level) setLevel(target, source)
        }
    }

    function clamp(raw) {
        return Math.max(minimum, Math.min(maximum, Math.round(raw)))
    }

    function setLevel(raw, source = "panel") {
        if (!available || !Number.isFinite(raw)) return
        if (source !== "automatic") manualInput()
        pending = []
        const target = clamp(raw)
        failed = false
        reportAdjustment = source === "bar"
        if (target === value) {
            // A slider or preset can match the cached level after a hardware change.
            if (writes.preview === null) {
                pending = [{level: target, source}]
                refresh()
            }
            return
        }
        writes.submit(target)
    }

    function nudge(steps, fine = false, source = "panel") {
        if (!available || !steps) return
        manualInput()
        if (writes.preview !== null) {
            setLevel(stepped(writes.preview, steps, fine), source)
            return
        }
        // Hardware keys may have changed either light since the last poll.
        pending.push({steps, fine, source})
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

    readonly property SliderWriter writes: SliderWriter {
        busy: root.writer.running
        onWrite: target => root.writer.exec(["timeout", "-k", "1", "3", "brightnessctl",
            "-c", root.keyboard ? "leds" : "backlight", "-d", root.name, "set", String(target)])
    }
    property Process writer: Process {
        onExited: code => {
            root.writes.finish(code === 0)
            if (root.writes.pending) return
            if (code !== 0 && root.writes.preview !== null) {
                root.failed = true
                root.writes.clear()
            }
            root.refresh()
        }
    }
}

import QtQuick
import Quickshell.Io

WidgetState {
    id: root
    readonly property var slider: spec.slider
    readonly property var reading: slider ? data[slider.field] : null
    readonly property bool hasValue: typeof reading === "number" && Number.isFinite(reading)
    readonly property real value: preview ?? (hasValue ? reading : 0)
    property var preview: null
    property var pending: null
    property bool stale: false
    property bool writing: false
    active: data.enabled ?? false

    onRefresh: {
        if (spec.status && !probe.running && !writing && !pending) {
            stale = false
            probe.running = true
        }
    }

    onTrigger: {
        if (spec.action && !writing) {
            preview = null
            run(spec.action)
        }
    }

    onAdjust: steps => {
        if (!slider || !hasValue) return
        nudge(slider.reverse_scroll ? -steps : steps)
    }

    function nudge(steps) {
        if (!slider || !hasValue) return
        if ((steps > 0 && value >= slider.max) || (steps < 0 && value <= slider.min)) return
        setValue(value + steps * (slider.step ?? 1))
    }

    function setValue(raw) {
        if (!slider || !hasValue || !Number.isFinite(raw)) return
        const step = slider.step ?? 1
        const rounded = slider.min + Math.round((raw - slider.min) / step) * step
        const target = Math.min(slider.max, Math.max(slider.min, rounded))
        if (target === value) return
        preview = target
        pending = slider.set.map(arg => arg === "{value}" ? String(target) : arg)
        if (!writing) flush.start()
    }

    // A drag can produce dozens of events. Keep only the latest value while
    // the previous write completes and confirm it with a fresh status read.
    property Timer flush: Timer {
        interval: 45
        onTriggered: {
            if (!root.writing && root.pending) root.run(root.pending)
        }
    }

    function run(args) {
        pending = null
        stale = probe.running
        writing = true
        action.command = ["timeout", "-k", "1", "5"].concat(args)
        action.running = true
    }

    property Process action: Process {
        onExited: code => {
            root.writing = false
            root.failed = code !== 0
            if (root.failed) {
                root.preview = null
                console.warn(root.spec.id, "action failed", code)
            }
            if (root.pending) root.flush.start()
            else if (!root.failed) Qt.callLater(root.refresh)
        }
    }

    property Process probe: Process {
        command: ["timeout", "-k", "1", "3"].concat(root.spec.status ?? [])
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (root.stale) {
                Qt.callLater(root.refresh)
                return
            }
            if (root.writing || root.pending) return
            root.preview = null
            try {
                if (code !== 0) throw Error("exit code " + code)
                const state = JSON.parse(output.text)
                if (typeof state.enabled !== "boolean") throw Error("expected boolean enabled")
                if (root.slider) {
                    const field = state[root.slider.field]
                    if (field != null && !Number.isFinite(field)) throw Error("expected numeric " + root.slider.field)
                }
                root.data = state
                root.failed = false
            } catch (error) {
                if (!root.failed) console.warn(root.spec.id, "invalid status", error)
                // Preserve the icon, but never adjust from a stale reading.
                root.data = {enabled: root.active}
                root.failed = true
            }
        }
    }

    property Timer poll: Timer {
        running: !!root.spec.status
        interval: (root.spec.interval ?? 30) * 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}

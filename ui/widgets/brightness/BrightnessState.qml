pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import Quickshell.Io

WidgetState {
    id: root
    component Light: Backlight {
        id: light
        onRefresh: root.refresh()
        onInvalidated: if (root.undoLight === light) root.undoLight = null
        onAdjusting: (previous, gesture) => {
            const continuing = gesture && gesture === root.lastGesture && root.undoLight === light
                && (gesture !== "step" || root.stepWindow.running)
            if (!continuing) root.previousLevel = previous
            root.lastGesture = gesture
            root.undoLight = light
            if (gesture === "step") root.stepWindow.restart()
        }
    }
    readonly property Backlight display: Light { keyboard: false }
    readonly property Backlight keyboard: Light { keyboard: true }
    readonly property BrightnessAutomation automation: BrightnessAutomation {
        widgetId: root.spec.id
        display: root.display
        onRefresh: root.refresh()
    }
    property Backlight undoLight: null
    property int previousLevel: 0
    property var lastGesture: null
    property Timer stepWindow: Timer { interval: 500 }
    readonly property bool canUndo: !!undoLight && undoLight.value !== previousLevel && !readFailed
    function undo() {
        if (!canUndo) return
        undoLight.setLevel(previousLevel, "automatic")
        undoLight = null
    }
    readonly property Backlight primary: display.available ? display : keyboard
    property bool again: false
    property bool readFailed: false
    property bool expanded: false
    property string candidates: ""
    property string preferred: ""
    available: display.available || keyboard.available
    failed: readFailed || display.failed || keyboard.failed
    symbol: !display.available ? "󰌌" : display.percent < 34 ? "󰃞" : display.percent < 67 ? "󰃟" : "󰃠"
    suffix: spec.show_label && available ? (readFailed ? "—" : primary.percent + "%") : ""
    data: ({
        percent: display.available && !readFailed ? display.confirmedPercent : null,
        keyboardPercent: keyboard.available && !readFailed ? keyboard.confirmedPercent : null,
        keyboardLevel: keyboard.available && !readFailed ? keyboard.level : null,
        keyboardMax: keyboard.available && !readFailed ? keyboard.maximum : null
    })
    panel: Component { BrightnessPanel { stateSource: root } }

    onAdjust: steps => {
        if (!readFailed) display.nudge(steps, fineScroll)
    }
    onRefresh: {
        if (selector.running) return
        if (probe.running) again = true
        else probe.running = true
    }

    // Consult Omarchy only when the set of competing display drivers changes.
    property Process selector: Process {
        command: ["timeout", "2", "omarchy-hw-display"]
        stdout: StdioCollector { id: choice }
        onExited: code => {
            root.preferred = code === 0 ? choice.text.trim() : ""
            Qt.callLater(root.refresh)
        }
    }

    function read(text) {
        const devices = []
        for (const line of text.trim().split("\n")) {
            const fields = line.split(",")
            const [name, kind, raw, , max] = fields
            // brightnessctl accepts globs. Never send it a pattern or a
            // generic LED such as Caps Lock, even on a keyboard-only system.
            if (fields.length !== 5 || !/^[A-Za-z0-9_.:-]+$/.test(name)
                    || !/^\d+$/.test(raw) || !/^\d+$/.test(max)) continue
            const level = Number(raw), maximum = Number(max)
            if (maximum < 1 || maximum > 2147483647 || level > maximum) continue
            devices.push({name, kind, level, maximum})
        }
        // Enumeration order can change after a hotplug.
        devices.sort((a, b) => a.name.localeCompare(b.name))
        const screens = devices.filter(d => d.kind === "backlight" && d.name !== "appletb_backlight")
        const names = screens.map(d => d.name).join(",")
        if (names !== candidates) {
            candidates = names
            if (screens.length > 1 && !spec.display_device) {
                selector.running = true
                return
            }
        }
        const screen = spec.display_device ? screens.find(d => d.name === spec.display_device)
            : screens.find(d => d.name === preferred) ?? screens[0]
        const keys = devices.find(d => d.kind === "leds" && d.name.includes("kbd_backlight")
            && (!spec.keyboard_device || d.name === spec.keyboard_device))
        display.observe(screen)
        automation.observe()
        keyboard.observe(keys)
    }

    property Process probe: Process {
        command: ["timeout", "-k", "1", "3", "brightnessctl", "-m", "-l"]
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: diagnostic }
        onExited: code => {
            if (root.again) {
                root.again = false
                Qt.callLater(root.refresh)
                return
            }
            // brightnessctl 0.5.1 reports an empty device list as a failure.
            const empty = code === 1 && diagnostic.text.trim() === "Failed to read any devices."
            root.readFailed = code !== 0 && !empty
            if (root.readFailed) {
                root.display.pending = []
                root.keyboard.pending = []
                return
            }
            root.read(empty ? "" : output.text)
        }
    }
    property Timer poll: Timer {
        interval: root.expanded ? 1200 : root.available ? 5000 : 30000
        running: true
        repeat: true
        onTriggered: if (!root.probe.running) root.refresh()
    }
    Component.onCompleted: refresh()
}

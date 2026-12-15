import QtQuick
import Quickshell.Io
import Quickshell.Services.UPower

QtObject {
    id: root
    required property var setCommand
    required property bool available
    readonly property var profiles: [
        {value: "power-saver", label: "Power saver", icon: "󰌪", fallback: "S"},
        {value: "balanced", label: "Balanced", icon: "󰗑", fallback: "B"},
        {value: "performance", label: "Performance", icon: "󰓅", fallback: "P"}
    ]
    property var options: []
    property string current: ""
    property string requested: ""
    property bool again: false
    property string failedProfile: ""
    readonly property bool busy: probe.running || !!requested || again
    readonly property string message: requested ? "Applying…" : !options.length
        ? (probe.running ? "Checking…" : "Unavailable") : failedProfile ? "Change failed" : ""

    // The Quickshell singleton defaults to Balanced even without a daemon.
    // Prime the list before the first unfold, then refresh on demand or
    // a daemon signal. There is no polling timer.
    onAvailableChanged: if (available) Qt.callLater(refresh)
    property Connections updates: Connections {
        target: PowerProfiles
        enabled: root.available
        function onProfileChanged() { root.refresh() }
        function onHasPerformanceProfileChanged() { root.refresh() }
    }

    function refresh() {
        if (!available || setter.running) return
        if (probe.running) again = true
        else probe.running = true
    }

    function choose(value) {
        if (!available || busy || !setCommand ||
                !options.some(option => option.value === value)) return
        // Omarchy can apply a profile before saving the preference fails.
        if (value === current && value !== failedProfile) return
        requested = value
        failedProfile = ""
        setter.command = ["timeout", "-k", "1", "5"].concat(setCommand, value)
        setter.running = true
    }

    property Process setter: Process {
        onExited: code => {
            if (code !== 0) root.failedProfile = root.requested
            Qt.callLater(root.refresh)
        }
    }

    property Process probe: Process {
        command: ["timeout", "-k", "1", "3", "powerprofilesctl", "list"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (root.again) {
                root.again = false
                Qt.callLater(root.refresh)
                return
            }
            const found = []
            let active = ""
            if (code === 0) {
                for (const line of output.text.split("\n")) {
                    const match = line.match(/^\s*(\*)?\s*([a-z-]+):\s*$/)
                    if (!match) continue
                    found.push(match[2])
                    if (match[1]) active = match[2]
                }
            }
            const options = root.profiles.some(option => option.value === active)
                ? root.profiles.filter(option => found.includes(option.value)) : []
            root.current = options.length ? active : ""
            if (root.requested && root.current !== root.requested) root.failedProfile = root.requested
            if (!root.requested && root.current !== root.failedProfile) root.failedProfile = ""
            root.requested = ""
            // Preserve keyboard focus when only the selection changed.
            if (JSON.stringify(options) !== JSON.stringify(root.options)) root.options = options
        }
    }
}

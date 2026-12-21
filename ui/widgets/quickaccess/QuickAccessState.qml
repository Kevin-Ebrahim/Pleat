pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../.."

WidgetState {
    id: root
    required property QtObject barWindow
    readonly property IdleInhibitor inhibitor: IdleInhibitor {
        window: root.barWindow
        enabled: false
    }
    active: inhibitor.enabled
    data: ({enabled: active})
    onTrigger: inhibitor.enabled = !inhibitor.enabled
    panel: Component { QuickAccessPanel { access: root } }

    property var catalog: null
    property string error: ""
    property string pending: ""
    readonly property bool loading: lookup.running
    onRefresh: if (!pending && !loading) {
        error = ""
        lookup.running = true
    }
    readonly property Process lookup: Process {
        command: ["timeout", "10", Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat", "quick-access"]
        stdout: StdioCollector { id: output }
        property string previous: ""
        onExited: code => {
            if (!code && output.text === previous && root.catalog) return
            let result
            try { if (!code) result = JSON.parse(output.text) }
            catch (e) { result = null }
            if (result) {
                previous = output.text
                root.catalog = result
                // Warm just the first three rows while the index is open.
                for (const entry of result.videos.slice(0, 6)) QuickPosters.request(entry)
            } else root.error = "Could not load Quick Access"
        }
    }

    function apply(theme, value) {
        if (pending || loading || !value) return
        error = ""
        pending = value
        change.command = ["timeout", "60", theme ? "omarchy-theme-set" : "omarchy-theme-bg-set", value]
        change.running = true
    }
    readonly property Process change: Process {
        onExited: code => {
            if (code) root.error = "Could not change " + (root.pending.startsWith("/") ? "wallpaper" : "theme")
            root.pending = ""
            root.lookup.running = true
        }
    }
}

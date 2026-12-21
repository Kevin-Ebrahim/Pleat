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
    readonly property int stripSize: 5
    function stripStart(index, length, first = 0) {
        if (index >= first && index < first + stripSize) return first
        return Math.max(0, Math.min(index - Math.floor(stripSize / 2), length - stripSize))
    }

    // Load the current wallpaper, then its strip and one neighbour on each side.
    // Only queue one decode at a time so direct selections can take priority.
    readonly property Instantiator wallpaperCache: Instantiator {
        id: prefetch
        property int next: 0
        model: []
        function warm(walls, current) {
            const first = root.stripStart(current, walls.length)
            const indices = walls.slice(first, first + root.stripSize).map((_, i) => first + i)
            indices.sort((a, b) => Math.abs(a - current) - Math.abs(b - current))
            if (walls.length > indices.length) indices.push((first + root.stripSize) % walls.length)
            if (walls.length > indices.length) indices.push((first + walls.length - 1) % walls.length)
            const entries = indices.map(i => walls[i])
            if (entries.length === model.length && entries.every((entry, i) =>
                    entry.value === model[i].value && entry.revision === model[i].revision)) return
            next = 0
            model = entries
        }
        delegate: QuickImage {
            required property int index
            required property var modelData
            visible: false
            entry: index <= prefetch.next ? modelData : null
            onStatusChanged: if (status === Image.Ready || status === Image.Error) prefetch.next = index + 1
        }
    }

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
                prefetch.warm(result.wallpapers, result.wallpaper ?? 0)
                // Warm just the first three rows while the index is open.
                for (const entry of result.videos.slice(0, 6)) QuickPosters.request(entry)
            } else root.error = "Could not load Quick Access"
        }
    }

    readonly property string copied: feedback.running ? clipboard.path : ""
    readonly property Timer feedback: Timer { interval: Style.copiedMs }
    function copy(entry) {
        if (!entry) return
        if (clipboard.running) {
            clipboard.next = entry
            return
        }
        feedback.stop()
        error = ""
        const path = entry.value
        const ext = path.split(".").pop().toLowerCase()
        const type = "image/" + (ext === "jpg" ? "jpeg" : ext)
        // Keep the original image bytes out of QML. File managers paste video
        // files from a URI list without reading the entire recording.
        clipboard.path = path
        clipboard.command = ["timeout", "10", "sh", "-c", entry.video
            ? 'test -f "$1" && exec wl-copy --type text/uri-list "$2"'
            : 'test -s "$1" && exec wl-copy --type "$2" < "$1"',
            "copy", path, entry.video ? StatePath.fileUrl(path) + "\r\n" : type]
        clipboard.running = true
    }
    readonly property Process copyProcess: Process {
        id: clipboard
        property string path
        property var next: null
        onExited: code => {
            if (next) {
                const entry = next
                next = null
                root.copy(entry)
            } else if (!code) root.feedback.restart()
            else root.error = code === 127 ? "Install wl-clipboard to copy captures" : "Could not copy capture"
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

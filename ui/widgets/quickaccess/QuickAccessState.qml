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
    iconColor: active ? Style.warm : null
    data: ({enabled: active})
    onActionRequested: inhibitor.enabled = !inhibitor.enabled
    panel: Component { QuickAccessPanel { access: root } }

    property var catalog: null
    readonly property int stripSize: 5
    function stripStart(index, length, first = 0) {
        if (index >= first && index < first + stripSize && first + stripSize <= length) return first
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
    readonly property string pending: change.next || change.value
    readonly property bool loading: lookup.running
    onRefresh: if (!pending && !loading) {
        error = ""
        lookup.read(false)
    }
    readonly property Process catalogProcess: Process {
        id: lookup
        property bool appearance: false
        function read(appearanceOnly) {
            appearance = appearanceOnly
            const pleat = Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat"
            command = ["timeout", "10", pleat, "quick-access"].concat(appearance ? ["--appearance"] : [])
            running = true
        }
        stdout: StdioCollector { id: output }
        property string previous: ""
        onExited: code => {
            if (change.next) {
                change.start(true, change.next)
                return
            }
            if (!code && output.text === previous && root.catalog) return
            let result
            try { if (!code) result = JSON.parse(output.text) }
            catch (e) { result = null }
            if (result) {
                previous = appearance ? "" : output.text
                root.catalog = appearance ? Object.assign({}, root.catalog, result) : result
                prefetch.warm(result.wallpapers, result.wallpaper ?? 0)
                if (appearance) return
                // Warm just the first three rows while the index is open.
                for (const entry of result.videos.slice(0, 6)) QuickPosters.request(entry)
            } else root.error = "Could not load Quick Access"
        }
    }

    readonly property string copied: feedback.running ? clipboard.path : ""
    readonly property Timer feedback: Timer { interval: Style.copiedMs }
    property bool animateCopy: false
    function copy(entry, pointer = false) {
        if (!entry) return
        animateCopy = pointer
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
                root.copy(entry, root.animateCopy)
            } else if (!code) root.feedback.restart()
            else root.error = code === 127 ? "Install wl-clipboard to copy captures" : "Could not copy capture"
        }
    }

    function apply(theme, value) {
        if (!value) return
        if (pending || loading) {
            // Keep only the latest choice while Omarchy finishes a switch.
            if (theme) change.next = value === change.value ? "" : value
            return
        }
        change.start(theme, value)
    }
    // Omarchy publishes the selection before it finishes retinting applications.
    readonly property FileView selection: FileView {
        path: change.theme && change.value
            ? Quickshell.env("HOME") + "/.local/state/omarchy/current/theme.name" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const name = text().trim()
            if (name && name === change.value && name !== root.catalog.theme)
                root.catalog = Object.assign({}, root.catalog, {theme: name})
        }
    }
    readonly property Process changeProcess: Process {
        id: change
        property bool theme: false
        property string value: ""
        property string next: ""
        function start(isTheme, selection) {
            root.error = ""
            theme = isTheme
            value = selection
            next = ""
            command = ["timeout", "60", theme ? "omarchy-theme-set" : "omarchy-theme-bg-set", value]
            running = true
        }
        onExited: code => {
            if (next) {
                start(true, next)
                return
            }
            if (code) root.error = "Could not change " + (theme ? "theme" : "wallpaper")
            value = ""
            lookup.read(true)
        }
    }
}

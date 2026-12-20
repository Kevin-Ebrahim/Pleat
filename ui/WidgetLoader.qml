pragma ComponentBehavior: Bound
import QtQuick

Loader {
    id: root
    required property string role
    required property string path
    required property var widget
    property Component candidate
    property int attempt: 0
    property var instance: null
    property bool initialized: false
    property bool blocked: false
    readonly property bool failed: blocked || status === Loader.Error
    readonly property var content: LiveConfig.preview ? instance : item
    readonly property real panelHeight: LiveConfig.preview ? instance?.height ?? 0 : implicitHeight

    // A versioned URL is a cache key. Compile at the original URL for
    // relative imports, then verify the file before creating any objects.
    // An intervening save cannot change the compiled component we hold.
    Component.onCompleted: {
        initialized = true
        load()
    }
    onPathChanged: if (initialized) load()

    function load() {
        if (!LiveConfig.preview) {
            if (path) setSource(path, {widget})
            else source = ""
            return
        }
        attempt = 0
        blocked = false
        if (instance) instance.destroy()
        instance = null
        candidate = path ? Qt.createComponent(path) : null
        check()
    }

    function check() {
        if (attempt || !candidate || candidate.status === Component.Loading) return
        attempt = LiveConfig.feedback.verify(path)
    }

    Connections {
        target: root.candidate
        function onStatusChanged() { root.check() }
    }

    Connections {
        target: LiveConfig.preview ? LiveConfig.feedback : null
        function onVerified(attempt: int, current: bool) {
            if (attempt !== root.attempt) return
            root.finish(current)
        }
    }

    function finish(current: bool) {
        let reason = ""
        if (!current) {
            reason = "File changed since validation. Save a valid definition to reload."
        } else if (candidate.status === Component.Error) {
            reason = candidate.errorString().trim()
        } else {
            instance = candidate.createObject(root, {widget})
            if (!instance) reason = candidate.errorString().trim() || "Could not create component"
            else if (role === "popup" && instance instanceof Item)
                instance.width = Qt.binding(() => root.width)
        }
        blocked = !instance
        if (blocked || role === "popup")
            LiveConfig.feedback.component(role, path, !blocked, reason)
    }
}

import QtQuick
import Quickshell.Services.Pipewire

QtObject {
    id: root
    required property bool output
    readonly property var node: output ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
    readonly property var audio: node?.audio ?? null
    readonly property bool muted: audio?.muted ?? false
    // Both the panel and bar consume the same confirmed mute change.
    property bool pointerMute: false
    property bool animateMute: false
    onMutedChanged: {
        animateMute = pointerMute
        pointerMute = false
    }
    readonly property int level: Math.round((audio?.volume ?? 0) * 100)
    readonly property var devices: Pipewire.nodes.values.filter(n =>
        !n.isStream && n.isSink === output && n.audio)
    function microphoneIcon(silent) { return silent ? "󰍭" : "󰍬" }
    readonly property string icon: {
        if (!output) return microphoneIcon(muted || !audio)
        if (!audio || muted || !level) return ""
        if (headphones(node)) return "󰋋"
        return level >= 67 ? "" : level >= 34 ? "" : ""
    }

    property PwObjectTracker tracker: PwObjectTracker { objects: root.node ? [root.node] : [] }

    function title(device) {
        return device?.description || device?.nickname || device?.name || "Unavailable"
    }

    function headphones(device) {
        return /head(phone|set)|earbuds/i.test(title(device))
    }

    // PipeWire treats the preferred device as a hint and may keep the old route.
    property var requestedDevice: null
    property bool routeRejected: false
    function finishRoute() {
        routeRejected = !!requestedDevice && node !== requestedDevice
        requestedDevice = null
    }
    readonly property Timer routeTimeout: Timer {
        interval: 3000
        running: !!root.requestedDevice
        onTriggered: root.finishRoute()
    }
    // PipeWire can select a temporary fallback before confirming the request.
    onNodeChanged: if (!requestedDevice || node === requestedDevice) finishRoute()
    onDevicesChanged: if (requestedDevice && !devices.includes(requestedDevice)) finishRoute()

    function select(device) {
        if (requestedDevice || !device || device === node || !devices.includes(device)) return
        routeRejected = false
        requestedDevice = device
        if (output) Pipewire.preferredDefaultAudioSink = device
        else Pipewire.preferredDefaultAudioSource = device
    }

    function adjust(steps, percent = 5) {
        if (audio) setVolume(audio.volume + steps * percent / 100)
    }

    function setVolume(value) {
        if (!audio) return
        audio.volume = Math.max(0, Math.min(1, value))
        if (output && audio.muted && value > 0) audio.muted = false
    }

    function toggleMute(pointer = false) {
        if (!audio) return
        pointerMute = pointer
        audio.muted = !audio.muted
    }
}

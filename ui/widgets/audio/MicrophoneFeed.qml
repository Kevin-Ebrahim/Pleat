pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire
import "../.."

CaptureFeed {
    id: feed
    // Follow actual source-to-app routes, including non-default microphones.
    // A capture of a speaker's monitor is not a microphone.
    routes: Pipewire.linkGroups.values.filter(group =>
        group.source?.type === PwNodeType.AudioSource && group.target?.type === PwNodeType.AudioInStream)
    // Peak monitors are streams too. Wait for metadata before accepting one
    // or the meter could keep its own microphone alive after the call ends.
    captures: liveRoutes.filter(group => group.target.properties["media.category"] !== "Monitor")
    property var inputs: []
    onCapturesChanged: {
        const next = [...new Set(captures.map(group => group.source))]
        // Adding a meter or another app on the same mic must not rebuild the meters.
        if (inputs.length === next.length && inputs.every((input, i) => input === next[i])) return
        inputs = next
        resetHistory()
    }

    function toggle(input) {
        if (input?.audio && inputs.includes(input)) input.audio.muted = !input.audio.muted
    }

    readonly property bool muted: inputs.length > 0 && inputs.every(input => input?.audio?.muted)
    onMutedChanged: resetHistory()
    // Quickshell's peak stream needs both front channels. Prefer a compatible
    // app stream for Pro Audio inputs, then try the microphone itself.
    function stereo(node) {
        const channels = node?.audio?.channels
        return channels?.includes(PwAudioChannel.FrontLeft) && channels.includes(PwAudioChannel.FrontRight)
    }
    readonly property var targets: inputs.map(input =>
        captures.find(group => group.source === input && stereo(group.target))?.target
            ?? (stereo(input) ? input : null))
    readonly property bool levelAvailable: inputs.every((input, i) => input?.audio?.muted || !!targets[i])
    onLevelAvailableChanged: resetHistory()

    readonly property Instantiator meters: Instantiator {
        model: feed.inputs
        delegate: PwNodePeakMonitor {
            required property var modelData
            required property int index
            node: feed.targets[index] ?? null
            enabled: !!node && !!modelData?.audio && !modelData.audio.muted
            // Keep brief peaks that fall between display samples.
            onPeakChanged: if (enabled) feed.pending = Math.max(feed.pending, peak)
        }
    }

    // Keep only the recent envelope. Both views read the same samples.
    readonly property int historySize: 39
    readonly property int sampleMs: 32

    // Fit the meter to recent speech. Allow loud peaks immediately, then
    // halve their influence every half second so a shout won't bury the next word.
    readonly property real noiseFloor: 0.05
    readonly property real minimumRange: 0.09
    readonly property real decay: Math.pow(0.5, sampleMs / 500)
    property real range: minimumRange

    function displayLevel(peak) {
        const signal = Math.max(0, peak - noiseFloor)
        range = Math.max(minimumRange, signal, range * decay)
        return signal / range
    }

    function resetHistory() {
        pending = 0
        range = minimumRange
        samples = []
    }
    property real pending: 0
    property var samples: []
    readonly property Timer sampler: Timer {
        interval: feed.sampleMs
        repeat: true
        running: feed.inputs.length > 0 && feed.levelAvailable && !feed.muted
        onTriggered: {
            let peak = feed.pending
            feed.pending = 0
            for (let i = 0; i < feed.meters.count; i++) {
                const meter = feed.meters.objectAt(i) as PwNodePeakMonitor
                if (meter?.enabled) peak = Math.max(peak, meter.peak)
            }
            const level = feed.displayLevel(peak)
            if (level || feed.samples.length) {
                const next = [...feed.samples.slice(1 - feed.historySize), level]
                feed.samples = next.some(value => value > 0) ? next : []
            }
        }
    }
}

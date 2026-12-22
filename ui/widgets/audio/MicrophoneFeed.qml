pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire

QtObject {
    id: feed
    // Follow actual source-to-app routes, including non-default microphones.
    // A capture of a speaker's monitor is not a microphone.
    readonly property var routes: Pipewire.linkGroups.values.filter(group =>
        group.source?.type === PwNodeType.AudioSource && group.target?.type === PwNodeType.AudioInStream)
    readonly property PwObjectTracker tracker: PwObjectTracker {
        objects: {
            const objects = new Set()
            for (const group of feed.routes) {
                objects.add(group)
                objects.add(group.source)
                objects.add(group.target)
            }
            return [...objects]
        }
    }

    // Peak monitors are streams too. Wait for metadata before accepting one
    // or the meter could keep its own microphone alive after the call ends.
    readonly property var captures: routes.filter(group => group.state === PwLinkState.Active
        && group.source?.ready && group.target?.ready && group.target.properties["media.category"] !== "Monitor")
    property var inputs: []
    onCapturesChanged: {
        const next = [...new Set(captures.map(group => group.source))]
        // Adding a meter or another app on the same mic must not rebuild the meters.
        if (inputs.length === next.length && inputs.every((input, i) => input === next[i])) return
        inputs = next
        resetHistory()
    }

    function clients(input) {
        const names = captures.filter(group => group.source === input).map(group =>
            group.target.properties["application.name"] || group.target.description || group.target.name || "Unknown app")
        return [...new Set(names)].join(", ")
    }

    function toggle(input) {
        if (input?.audio && inputs.includes(input)) input.audio.muted = !input.audio.muted
    }

    readonly property bool muted: inputs.length > 0 && inputs.every(input => input?.audio?.muted)
    onMutedChanged: resetHistory()
    readonly property Instantiator meters: Instantiator {
        model: feed.inputs
        delegate: PwNodePeakMonitor {
            required property var modelData
            // Meter the app side of the route. Pro Audio devices can expose AUX
            // channels that Quickshell cannot match to its stereo peak stream.
            node: feed.captures.find(group => group.source === modelData)?.target ?? null
            enabled: !!node && !!modelData?.audio && !modelData.audio.muted
            // Keep brief peaks that fall between display samples.
            onPeakChanged: if (enabled) feed.pending = Math.max(feed.pending, peak)
        }
    }

    // Keep only the recent envelope. Both views read the same samples.
    readonly property int historySize: 39
    readonly property int sampleMs: 32

    // Keep room noise near the baseline. Give quiet speech more of the
    // available height and roll off gradually for louder voices.
    function displayLevel(peak) {
        const aboveFloor = Math.max(0, peak - 0.035)
        return Math.min(1, Math.log(1 + 12 * aboveFloor) / Math.log(11))
    }

    function resetHistory() {
        pending = 0
        samples = []
    }
    property real pending: 0
    property var samples: []
    readonly property Timer sampler: Timer {
        interval: feed.sampleMs
        repeat: true
        running: feed.inputs.length > 0 && !feed.muted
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

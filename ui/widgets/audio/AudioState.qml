pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    animateIcon: playback.animateMute
    readonly property AudioDevice playback: AudioDevice { output: true }
    readonly property AudioDevice capture: AudioDevice { output: false }

    symbol: playback.icon
    active: playback.muted
    iconColor: active ? Style.warm : null
    onActionRequested: byPointer => {
        if (!playback.audio) return
        playback.toggleMute(byPointer)
        feedback(playback.level, playback.muted)
    }
    onAdjust: steps => {
        if (!playback.audio) return
        playback.adjust(steps)
        feedback(playback.level, playback.muted)
    }
    data: ({
        output: playback.level, input: capture.level, muted: playback.muted,
        outputs: playback.devices.length, inputs: capture.devices.length
    })
    panel: Component {
        AudioPanel { widget: root; playback: root.playback; capture: root.capture }
    }
}

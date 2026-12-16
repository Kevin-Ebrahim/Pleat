pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    readonly property AudioDevice playback: AudioDevice { output: true }
    readonly property AudioDevice capture: AudioDevice { output: false }

    symbol: playback.icon
    active: playback.muted
    onTrigger: {
        if (!playback.audio) return
        playback.toggleMute(pointerActivation)
        feedback(playback.level, playback.muted)
    }
    onAdjust: steps => {
        if (!playback.audio) return
        playback.setVolume(playback.level / 100 + steps * 0.05)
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

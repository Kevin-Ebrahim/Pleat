pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    readonly property AudioDevice playback: AudioDevice { output: true }
    readonly property AudioDevice capture: AudioDevice { output: false }

    symbol: playback.icon
    active: playback.muted
    onTrigger: playback.toggleMute()
    onAdjust: steps => playback.setVolume(playback.level / 100 + steps * 0.05)
    data: ({
        output: playback.level, input: capture.level, muted: playback.muted,
        outputs: playback.devices.length, inputs: capture.devices.length
    })
    panel: Component {
        AudioPanel { tones: root.tones; playback: root.playback; capture: root.capture }
    }
}

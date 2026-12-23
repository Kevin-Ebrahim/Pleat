pragma ComponentBehavior: Bound
import QtQuick
import "../.."

CapturePanel {
    id: root
    readonly property MicrophoneFeed feed: capture.feed

    MicrophoneWave {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 231); height: 54
        visible: root.capture.active && root.feed.levelAvailable
        ink: root.feed.muted ? root.tones.muted : root.tones.accent
        feed: root.feed
        motionEnabled: root.tones.motionEnabled
    }
    Text {
        visible: !root.capture.active || !root.feed.levelAvailable
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: root.tones.family
        font.pixelSize: 13
        color: root.tones.muted
        text: root.capture.active ? "Level unavailable" : "No microphone in use"
    }
    Repeater {
        model: root.feed.inputs
        CaptureDevice {
            id: device
            readonly property bool muted: modelData?.audio?.muted ?? false
            width: root.width
            tones: root.tones
            fallback: root.capture.title
            detail: root.feed.clients(device.modelData) + (device.muted ? " · Muted" : " · Live")
            Item { width: 1; height: 8 }
            PanelButton {
                width: parent.width; height: 38
                radius: height / 2
                tones: root.tones
                backgroundColor: Qt.alpha(tones.accent, 0.14)
                labelColor: tones.accent
                label: device.muted ? "Unmute microphone" : "Mute microphone"
                onActivated: root.feed.toggle(device.modelData)
            }
        }
    }
}

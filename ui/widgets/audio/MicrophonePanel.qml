pragma ComponentBehavior: Bound
import QtQuick
import "../.."

CapturePanel {
    id: root
    readonly property MicrophoneFeed feed: capture.feed

    MicrophoneWave {
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 231); height: 54
        visible: root.capture.active
        ink: root.feed.muted ? root.tones.muted : root.tones.accent
        feed: root.feed
        motionEnabled: root.tones.motionEnabled
    }
    Text {
        visible: !root.capture.active
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: root.tones.family
        font.pixelSize: 13
        color: root.tones.muted
        text: "No microphone in use"
    }
    Repeater {
        model: root.feed.inputs
        Column {
            id: device
            required property var modelData
            readonly property bool muted: modelData?.audio?.muted ?? false
            width: root.width
            spacing: 4
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.family: root.tones.family
                font.pixelSize: 15
                font.bold: true
                color: root.tones.ink
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                text: device.modelData?.description || device.modelData?.nickname || device.modelData?.name || "Microphone"
            }
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.muted
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                text: root.feed.clients(device.modelData) + (device.muted ? " · Muted" : " · Live")
            }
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

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

CapturePanel {
    id: root
    readonly property string activityCaption: capture.title

    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: root.tones.family
        font.pixelSize: 38
        font.bold: true
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 19
        color: root.tones.ink
        text: root.capture.activityText
        visible: root.capture.active
    }
    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: root.tones.family
        font.pixelSize: 13
        wrapMode: Text.WordWrap
        color: RecordingFeed.stopFailed ? root.tones.accent : root.tones.muted
        text: {
            if (RecordingFeed.failed) return "Recording status unavailable"
            if (!root.capture.active) return "No screen recording"
            if (RecordingFeed.stopFailed) return "Could not stop recording"
            const size = root.capture.reading?.size
            return size ? "Screen recording · " + size : "Screen recording"
        }
    }
    PanelButton {
        width: parent.width; height: 38
        radius: height / 2
        visible: root.capture.active
        tones: root.tones
        backgroundColor: Qt.alpha(tones.accent, 0.14)
        labelColor: tones.accent
        actionId: root.capture.activityShortcut.actionId
        label: root.capture.activityShortcut.label
        enabled: root.capture.activityShortcut.enabled
        onActivated: RecordingFeed.stop()
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var recording
    property PopupPage islandPage
    readonly property var tones: recording.tones
    readonly property string activityCaption: recording.title
    readonly property Component islandHeader: islandPage?.islandHeader?.paired ? null : close
    spacing: 12

    Component {
        id: close
        Item {
            PopupCloseButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                title: root.recording.title
                tones: root.tones
                onDismissed: immediate => root.islandPage.host.dismiss(immediate)
            }
        }
    }

    Connections {
        target: root.recording
        function onActiveChanged() {
            if (!root.recording.active && root.islandPage?.presented) root.islandPage.host.dismiss()
        }
    }

    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: root.tones.family
        font.pixelSize: 38
        font.bold: true
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 19
        color: root.tones.ink
        text: root.recording.activityText
        visible: root.recording.active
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
            if (!root.recording.active) return "No screen recording"
            if (RecordingFeed.stopFailed) return "Could not stop recording"
            const size = root.recording.reading?.size
            return size ? "Screen recording · " + size : "Screen recording"
        }
    }
    PanelButton {
        width: parent.width; height: 38
        radius: height / 2
        visible: root.recording.active
        tones: root.tones
        backgroundColor: Qt.alpha(tones.accent, 0.14)
        labelColor: tones.accent
        label: root.recording.activityShortcut.label
        enabled: root.recording.activityShortcut.enabled
        onActivated: RecordingFeed.stop()
    }
}

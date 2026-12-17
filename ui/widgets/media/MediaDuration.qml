import QtQuick
import "../.."

PanelButton {
    id: root
    required property var media
    required property real seconds
    property bool remaining: true
    anchors.right: parent.right; anchors.rightMargin: -7
    height: 26
    width: implicitWidth - 6
    visible: root.media.timed
    tones: root.media.tones
    labelColor: root.media.tones.muted
    Accessible.name: root.remaining ? "Show total duration" : "Show remaining time"
    label: root.remaining ? "−" + root.media.formatTime(Math.ceil(root.media.duration - root.seconds))
                          : root.media.formatTime(root.media.duration)
    onActivated: root.remaining = !root.remaining
}

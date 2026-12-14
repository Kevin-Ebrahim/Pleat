import QtQuick
import "../.."

Item {
    id: root
    property var tones: Style
    required property AudioDevice playback
    required property AudioDevice capture
    implicitHeight: inputRow.y + inputRow.height

    AudioChannel {
        tones: root.tones
        id: outputRow
        width: parent.width
        channel: root.playback
    }
    Rectangle {
        id: divider
        y: outputRow.height + 12
        width: parent.width; height: 1
        color: root.tones.line
    }
    AudioChannel {
        tones: root.tones
        id: inputRow
        y: divider.y + 17; width: parent.width
        channel: root.capture
    }
}

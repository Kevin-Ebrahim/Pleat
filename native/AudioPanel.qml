import QtQuick

Item {
    id: root
    required property AudioDevice playback
    required property AudioDevice capture
    implicitHeight: inputRow.y + inputRow.height

    AudioChannel {
        id: outputRow
        width: parent.width
        channel: root.playback
        onChoosingChanged: if (choosing) inputRow.choosing = false
    }
    Rectangle {
        id: divider
        y: outputRow.height + 16
        width: parent.width; height: 1
        color: Style.line
    }
    AudioChannel {
        id: inputRow
        y: divider.y + 17; width: parent.width
        channel: root.capture
        onChoosingChanged: if (choosing) outputRow.choosing = false
    }
}

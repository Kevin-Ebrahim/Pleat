pragma ComponentBehavior: Bound
import QtQuick
import qs

Item {
    id: panel
    required property var widget
    implicitHeight: Math.max(message.implicitHeight, copy.height)

    Text {
        id: message
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, copy.x - 12)
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        text: panel.widget.spec.settings.message
        color: panel.widget.tones.ink
        font.family: panel.widget.tones.family
        font.pixelSize: 14
    }

    CopyButton {
        id: copy
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        tones: panel.widget.tones
        subject: "note"
        value: message.text
        enabled: value.length > 0
    }
}

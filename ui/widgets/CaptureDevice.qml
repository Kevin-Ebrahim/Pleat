pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: device
    required property var modelData
    required property var tones
    required property string fallback
    required property string detail
    spacing: 4
    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: device.tones.family
        font.pixelSize: 15
        font.bold: true
        color: device.tones.ink
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: device.modelData?.description || device.modelData?.nickname || device.modelData?.name || device.fallback
    }
    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        font.family: device.tones.family
        font.pixelSize: 12
        color: device.tones.muted
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: device.detail
    }
}

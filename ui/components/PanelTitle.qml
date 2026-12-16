import QtQuick

Text {
    required property var tones
    height: parent.height
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
    font.family: tones.family
    font.pixelSize: 17
    font.bold: true
    color: tones.ink
}

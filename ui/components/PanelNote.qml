import QtQuick

Text {
    required property var tones
    width: parent.width
    textFormat: Text.PlainText
    wrapMode: Text.Wrap
    font.family: tones.family
    font.pixelSize: 13
    color: tones.muted
}

import QtQuick
import ".."

Text {
    required property var tones
    required property string title
    required property bool rejected
    property string failure: width < 96 ? "Failed" : "Change failed"
    text: rejected ? failure : title
    textFormat: Text.PlainText
    font.family: tones.family
    font.pixelSize: 12
    fontSizeMode: Text.HorizontalFit
    minimumPixelSize: 10
    elide: Text.ElideRight
    color: rejected ? Style.config.theme.palette.red : tones.muted
}

import QtQuick
import "../.."

Rectangle {
    property bool outlined: false
    width: 6 + 2 * border.width
    height: width
    radius: width / 2
    color: Style.config.theme.palette.orange
    border.width: outlined ? 1.5 : 0
    border.color: Style.paper
}

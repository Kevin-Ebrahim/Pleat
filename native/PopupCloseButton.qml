import QtQuick

MouseArea {
    id: button
    required property string title
    property real fold: 1
    signal dismissed()

    width: Style.diameter; height: width
    x: parent.width - width - 12 * fold
    y: 12 * fold
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: dismissed()
    Accessible.role: Accessible.Button
    Accessible.name: "Close " + title
    Accessible.onPressAction: dismissed()
    Glyph {
        anchors.centerIn: parent
        icon: "󰅖"
        fallback: "×"
        tint: button.containsMouse ? Style.accent : Style.muted
    }
}

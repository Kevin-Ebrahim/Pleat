import QtQuick

Rectangle {
    id: root
    required property var tones
    required property string hint
    property bool secret: false
    property alias input: field
    signal accepted()
    signal moveDown()
    height: 34
    radius: 9
    color: "transparent"
    border.width: field.activeFocus ? tones.focusWidth : 1
    border.color: field.activeFocus ? tones.accent : tones.line
    TextInput {
        id: field
        anchors.fill: parent
        anchors.leftMargin: 11
        anchors.rightMargin: 11
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        font.family: root.tones.family
        font.pixelSize: 13
        color: root.tones.ink
        selectionColor: root.tones.accent
        selectedTextColor: root.tones.paper
        activeFocusOnTab: true
        Accessible.name: root.hint
        echoMode: root.secret ? TextInput.Password : TextInput.Normal
        passwordMaskDelay: 0
        inputMethodHints: root.secret ? Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText : Qt.ImhNone
        onAccepted: root.accepted()
        Keys.onDownPressed: root.moveDown()
    }
    Text {
        anchors.left: field.left
        anchors.verticalCenter: parent.verticalCenter
        visible: !field.text && !field.inputMethodComposing
        text: root.hint
        color: root.tones.muted
        font: field.font
    }
}

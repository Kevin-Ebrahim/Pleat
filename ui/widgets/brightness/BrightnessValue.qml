pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    required property var tones
    required property string title
    required property int percent
    property int initialPercent: percent
    property bool allowOff: false
    property string error: ""
    property bool compact: false
    property color tint: tones.accent
    signal submitted(int value)

    width: error ? valueLabel.implicitWidth + 8 : 54
    height: 30

    PanelButton {
        id: reading
        anchors.fill: parent
        visible: !editor.visible
        tones: root.tones
        label: "Edit " + root.title + " brightness"
        Accessible.description: valueLabel.text
        backgroundColor: root.compact ? Qt.alpha(tones.ink, 0.065) : "transparent"
        labelOpacity: 0
        Text {
            id: valueLabel
            anchors.centerIn: parent
            font.family: root.tones.family
            font.pixelSize: root.compact ? 13 : 14
            font.bold: !root.compact
            color: root.error ? Style.config.theme.palette.red : root.tint
            text: root.error || (root.percent < 0 ? "Set" : root.percent + "%")
        }
        onActivated: {
            editor.visible = true
            editor.input.text = String(root.initialPercent)
            editor.input.forceActiveFocus()
            editor.input.selectAll()
        }
    }
    PanelField {
        id: editor
        anchors.fill: parent
        visible: false
        tones: root.tones
        hint: "%"
        input.maximumLength: 3
        input.horizontalAlignment: TextInput.AlignHCenter
        input.validator: IntValidator { bottom: root.allowOff ? 0 : 1; top: 100 }
        input.onActiveFocusChanged: if (!editor.input.activeFocus) editor.visible = false
        Keys.onEscapePressed: close()
        function close() {
            visible = false
            reading.forceActiveFocus()
        }
        onAccepted: {
            if (!input.acceptableInput) return
            root.submitted(Number(input.text))
            close()
        }
    }
}

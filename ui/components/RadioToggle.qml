import QtQuick
import ".."

Item {
    id: root
    required property var tones
    property string icon: ""
    property color iconColor: mark.displayedChecked ? tones.accent : tones.muted
    required property string label
    property string accessibleName: label
    property string fallback: ""
    property alias preview: mark.preview
    required property bool checked
    required property bool busy
    property Item trailingControl
    signal toggled(bool byPointer)

    readonly property real switchX: x + mark.x + Style.switchInset
    width: parent.width
    height: 36
    function activate(byPointer = false) { mark.activate(byPointer) }

    Glyph {
        id: glyph
        visible: !!root.icon || !!root.fallback
        x: Style.rowInset
        anchors.verticalCenter: parent.verticalCenter
        family: root.tones.family
        icon: root.icon
        fallback: root.fallback
        tint: root.iconColor
    }
    Text {
        x: glyph.visible ? Style.rowLabelX : Style.rowInset
        width: Math.max(0, (root.trailingControl?.visible ? root.trailingControl.x - root.x : mark.x) - x)
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 11
        anchors.verticalCenter: parent.verticalCenter
        text: root.label
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.tones.ink
        font.family: root.tones.family
        font.pixelSize: glyph.visible ? 15 : 13
    }
    SwitchMark {
        id: mark
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        checked: root.checked
        tones: root.tones
        label: root.accessibleName
        busy: root.busy
        onToggled: byPointer => root.toggled(byPointer)
    }
}

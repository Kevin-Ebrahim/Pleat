pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property var tones
    required property string title
    required property var options
    required property int selectedIndex
    required property string displayText
    property string description: displayText
    property string icon: ""
    property string fallback: ""
    property bool rejected: false
    property bool pending: false
    property int menuWidth: 240
    readonly property alias down: control.down
    signal activated(int index)

    height: 35
    Text {
        x: Style.rowInset
        width: Math.max(0, control.x - x - 4)
        anchors.verticalCenter: parent.verticalCenter
        font.family: root.tones.family
        font.pixelSize: 12
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 10
        elide: Text.ElideRight
        color: root.rejected ? Style.config.theme.palette.red : root.tones.muted
        text: root.rejected ? (width < 96 ? "Failed" : "Change failed")
                            : (width < 96 ? "Profile" : root.title)
    }
    PanelSelector {
        id: control
        anchors.right: parent.right
        height: parent.height
        width: Math.min(Math.max(0, root.width - 65), caption.implicitWidth + leftPadding + rightPadding)
        padding: 7
        tones: root.tones
        model: root.options
        textRole: "label"
        pending: root.pending
        selectedIndex: root.selectedIndex
        alignRight: true
        menuWidth: Math.min(root.menuWidth, root.width)
        tintSelection: true
        Accessible.name: root.title
        Accessible.description: root.description
        onActivated: index => root.activated(index)
        contentItem: Text {
            id: caption
            leftPadding: symbol.visible ? symbol.width + 6 : 0
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            elide: Text.ElideRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 11
            font.family: root.tones.family
            font.pixelSize: root.width < 265 ? 12 : 13
            color: root.pending || !root.enabled ? root.tones.muted : root.tones.ink
            text: root.displayText
            Glyph {
                id: symbol
                anchors.verticalCenter: parent.verticalCenter
                visible: !!root.icon
                icon: root.icon
                fallback: root.fallback
                family: root.tones.family
                tint: root.tones.accent
                size: 16
            }
        }
    }
}

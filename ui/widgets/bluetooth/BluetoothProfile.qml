pragma ComponentBehavior: Bound
import QtQuick
import "../.."

PanelSelector {
    id: root
    required property string address
    required property BluetoothProfileState profiles
    readonly property var options: profiles.options
    readonly property bool rejected: !!address && profiles.rejectedAddress === address
    Binding {
        target: root.profiles
        property: "address"
        value: root.address
        Component.onDestruction: when = false
    }
    Timer {
        interval: 3000
        repeat: true
        running: !root.down && !root.pending && !root.profiles.unavailable
        onTriggered: root.profiles.refresh()
    }
    onActivated: index => { if (enabled) profiles.choose(index) }
    height: 35
    enabled: visible && !pending
    pending: profiles.pending
    model: options
    textRole: "label"
    selectedIndex: options.findIndex(p => p.id === profiles.current)
    displayText: options[selectedIndex]?.label ?? ""
    alignRight: true
    menuWidth: Math.min(width, 240)
    tintSelection: true
    Accessible.name: "Audio profile"
    Accessible.description: displayText
    contentItem: Item {
        Text {
            id: title
            anchors.verticalCenter: parent.verticalCenter
            text: root.rejected ? "Change failed" : "Audio profile"
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.rejected ? Style.config.theme.palette.red : root.tones.muted
        }
        Text {
            anchors.left: title.right
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: root.displayText || "Select"
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 11
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.pixelSize: 13
            color: root.tones.ink
        }
    }
}

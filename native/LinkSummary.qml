pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

Rectangle {
    id: root
    required property var tones
    required property var device
    required property string title
    required property string detail
    required property bool busy
    signal activated()

    readonly property bool connected: !!device?.connected
    readonly property string interfaceName: visible && connected ? device.name : ""
    property string address: ""
    onInterfaceNameChanged: refresh()
    onTitleChanged: refresh()
    function refresh() {
        address = ""
        Qt.callLater(probe.read)
    }
    // Only ask for an address while the popup exists. Discard answers for
    // a previous interface or association, even when its name is reused.
    Process {
        id: probe
        property bool again: false
        function read() {
            if (running) {
                again = true
                return
            }
            again = false
            if (!root.interfaceName) return
            command = ["timeout", "3", "nmcli", "-g", "IP4.ADDRESS", "device", "show", root.interfaceName]
            running = true
        }
        stdout: StdioCollector { id: result }
        onExited: code => {
            if (again) Qt.callLater(read)
            else if (code === 0) root.address = result.text.split("/")[0].trim()
        }
    }

    height: Math.max(68, details.y + details.implicitHeight + 12)
    radius: 12
    color: Qt.alpha(connected ? tones.accent : tones.line, connected ? 0.12 : 0.36)
    Text {
        x: 12; y: 10
        width: Math.max(0, action.x - x - 5)
        text: root.title
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: root.tones.family
        font.pixelSize: 14
        font.bold: true
        color: root.connected ? root.tones.accent : root.tones.ink
    }
    PanelButton {
        id: action
        x: parent.width - width - 4; y: 4
        label: root.connected ? "Disconnect" : "Connect"
        enabled: !root.busy && !!root.device?.nmManaged
        tones: root.tones
        onActivated: root.activated()
    }
    Text {
        id: details
        x: 12; y: 39
        width: parent.width - 24
        text: [root.address || root.device?.name, root.detail].filter(Boolean).join("  ·  ")
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
    }
}

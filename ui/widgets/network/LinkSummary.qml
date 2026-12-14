pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."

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
    // A DHCP renewal can change the address without changing the connection.
    Timer {
        interval: 3000
        repeat: true
        running: root.enabled && !!root.interfaceName
        onTriggered: if (!probe.running) probe.read()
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
            else root.address = code === 0 ? result.text.split("/")[0].trim() : ""
        }
    }

    height: Math.max(68, metric.y + metric.height + 12)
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
        width: metric.stacked ? parent.width - 24 : metric.x - x - 6
        text: root.address || root.device?.name || ""
        textFormat: Text.PlainText
        elide: Text.ElideRight
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
    }
    // Decide the layout before nmcli replaces the interface name.
    TextMetrics {
        id: addressWidth
        font: details.font
        text: "255.255.255.255"
    }
    Text {
        id: metric
        readonly property bool stacked: parent.width - 30 < addressWidth.advanceWidth + implicitWidth
        x: stacked ? details.x : parent.width - width - 12
        y: stacked ? details.y + details.height + 2 : details.y
        text: root.detail
        font: details.font
        color: root.tones.muted
    }
}

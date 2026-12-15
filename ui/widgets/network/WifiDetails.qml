pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Column {
    id: root
    required property var stateSource
    required property WifiInfo info
    required property var profile
    required property string signalLabel
    required property string message
    readonly property var tones: stateSource.tones
    readonly property string uuid: profile?.uuid ?? info.uuid
    readonly property bool connected: !profile || info.isActive(uuid)
    readonly property bool inUse: info.inUse(uuid)
    readonly property bool canForget: !!uuid && info.identityKnown && !!info.activeUuids
    onInUseChanged: confirming = false
    onCanForgetChanged: confirming = false
    onConnectedChanged: confirming = false
    property bool confirming: false
    onUuidChanged: confirming = false
    onVisibleChanged: confirming = false
    Keys.onEscapePressed: event => {
        if (confirming) confirming = false
        else event.accepted = false
    }
    spacing: 12

    component Label: Text {
        textFormat: Text.PlainText
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: root.width < 255 ? 12 : 13
        verticalAlignment: Text.AlignVCenter
    }
    Item {
        width: parent.width; height: 22
        Label {
            visible: root.confirming
            width: parent.width; height: parent.height
            color: root.tones.accent
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            text: root.inUse ? "Forget this network and disconnect?" : "Forget this saved network?"
        }
        Spinner {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            active: !root.connected && root.stateSource.busy
            tones: root.tones
        }
        Rectangle {
            visible: !root.confirming
            x: 1; y: 8
            width: 7; height: 7; radius: 4
            color: root.tones.accent
        }
        Label {
            x: 17; height: parent.height
            color: root.tones.accent
            visible: !root.confirming
            text: root.connected ? "Connected" : "Saved network"
        }
        Label {
            anchors.right: parent.right
            visible: root.connected && !root.confirming
            height: parent.height
            text: [root.info.band, root.signalLabel].filter(Boolean).join("  ·  ")
            font.pixelSize: root.width < 255 ? 10 : 12
        }
    }
    WifiTraffic {
        width: parent.width
        visible: root.connected
        tones: root.tones
        iface: root.info.iface
    }
    component Metric: Item {
        id: metric
        required property string label
        required property string value
        property bool copyable: false
        width: root.width; height: 29
        Label {
            id: key
            height: parent.height
            text: metric.label
        }
        Label {
            anchors.right: parent.right
            anchors.rightMargin: metric.copyable ? 25 : 0
            width: parent.width - key.width - anchors.rightMargin - 5
            height: parent.height
            horizontalAlignment: Text.AlignRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            elide: Text.ElideRight
            color: root.tones.ink
            text: metric.value || "—"
        }
        PanelIconButton {
            anchors.right: parent.right
            anchors.rightMargin: -3
            visible: metric.copyable && !!metric.value
            width: 25; height: 29
            size: 14
            tones: root.tones
            label: copied.running ? "Copied" : "Copy " + metric.label
            icon: copied.running ? "󰄬" : "󰆏"
            fallback: copied.running ? "✓" : "⧉"
            onActivated: {
                Quickshell.clipboardText = metric.value
                copied.restart()
            }
            Timer { id: copied; interval: 1100 }
        }
        onValueChanged: copied.stop()
    }
    Column {
        visible: root.connected
        width: parent.width
        Metric { label: "IP address"; value: root.info.address; copyable: true }
        Metric { label: "Gateway"; value: root.info.gateway; copyable: true }
        Metric { label: "Link speed"; value: root.info.speed }
        Metric { label: "Frequency"; value: root.info.frequency ? root.info.frequency + " MHz" : "" }
        Metric { label: "Security"; value: root.stateSource.securityName(root.stateSource.current) }
    }
    Label {
        visible: !!text
        width: parent.width
        wrapMode: Text.Wrap
        color: root.tones.accent
        text: root.confirming ? "" : root.message
    }
    Rectangle { width: parent.width; height: 1; color: root.tones.line }
    Item {
        width: parent.width; height: 36
        enabled: !root.stateSource.busy
        PanelButton {
            id: forget
            y: 2; height: 34
            enabled: root.canForget
            label: root.confirming ? "Cancel" : "Forget…"
            tones: root.tones
            fontSize: 13
            labelOpacity: 0.8
            onActivated: {
                root.stateSource.error = ""
                root.confirming = !root.confirming
            }
        }
        PanelButton {
            y: 2; height: 34
            width: Math.min(121, parent.width - forget.width - 4)
            anchors.right: parent.right
            enabled: root.connected || root.info.identityKnown
            label: root.confirming ? "Forget" : root.connected ? "Disconnect" : "Connect"
            tones: root.tones
            backgroundColor: Qt.alpha(tones.ink, 0.08)
            fontSize: 13
            onActivated: {
                if (root.confirming || !root.connected) root.stateSource.useProfile(root.uuid, root.confirming)
                else root.stateSource.leave(root.stateSource.wifi)
                root.confirming = false
            }
        }
    }
}

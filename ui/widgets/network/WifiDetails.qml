pragma ComponentBehavior: Bound
import QtQuick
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
    readonly property bool canForget: info.canForget(uuid)
    readonly property bool confirming: actions.confirming
    signal confirmRequested()
    onInUseChanged: actions.confirming = false
    onConnectedChanged: actions.confirming = false
    onUuidChanged: actions.confirming = false
    function requestForget(byPointer) { actions.requestForget(byPointer) }
    function cancelForget(byPointer) { return actions.cancelForget(byPointer) }
    spacing: 12

    component Label: Text {
        textFormat: Text.PlainText
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: root.width < 255 ? 12 : 13
        verticalAlignment: Text.AlignVCenter
    }
    Item {
        width: parent.width; height: root.connected ? 22 : 28
        Label {
            visible: root.confirming
            opacity: actions.confirmationOpacity
            width: parent.width; height: parent.height
            color: root.tones.ink
            font.pixelSize: root.width < 255 ? 12 : 14
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            text: !root.inUse ? "Forget this saved network?"
                : width < 255 ? "Forget and disconnect?" : "Forget this network and disconnect?"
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
        CopyButton {
            anchors.right: parent.right
            anchors.rightMargin: -3
            visible: metric.copyable && !!metric.value
            width: 25; height: 29
            tones: root.tones
            subject: metric.label
            value: metric.value
        }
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
    Rectangle { visible: root.connected; width: parent.width; height: 1; color: root.tones.line }
    ForgetActions {
        id: actions
        tones: root.tones
        enabled: !root.stateSource.busy
        canForget: root.canForget
        canAct: root.connected || root.info.identityKnown
        actionLabel: root.connected ? "Disconnect" : "Connect"
        onConfirmRequested: {
            root.stateSource.error = ""
            root.confirmRequested()
        }
        onTriggered: forget => {
            if (forget || !root.connected) root.stateSource.useProfile(root.uuid, forget)
            else root.stateSource.leave(root.stateSource.wifi)
        }
    }
}

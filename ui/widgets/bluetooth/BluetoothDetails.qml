pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var stateSource
    required property var device
    required property string icon
    required property string kind
    required property string status
    readonly property var tones: stateSource.tones
    readonly property bool saved: !!device && stateSource.saved(device)
    readonly property bool pairing: stateSource.operation === "pair" && device === stateSource.target
    readonly property bool pending: stateSource.busy && device === stateSource.target
    readonly property bool changingProfile: profile.selector?.pending ?? false
    readonly property bool connected: !!device?.connected
    readonly property bool confirming: actions.confirming
    signal confirmRequested()
    onDeviceChanged: actions.confirming = false
    onConnectedChanged: actions.confirming = false
    function cancelForget(byPointer) { return actions.cancelForget(byPointer) }
    spacing: 12

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: root.width < 265 ? 12 : 13
        textFormat: Text.PlainText
        elide: Text.ElideRight
        color: root.tones.muted
        verticalAlignment: Text.AlignVCenter
    }
    Rectangle {
        width: parent.width; height: 44
        radius: 10
        color: Qt.alpha(root.tones.accent, 0.12)
        Glyph {
            x: 9; anchors.verticalCenter: parent.verticalCenter
            family: root.tones.family
            icon: root.icon
            fallback: "BT"
            tint: root.tones.accent
            opacity: 1 - spinner.opacity
        }
        Spinner {
            id: spinner
            x: 11; anchors.verticalCenter: parent.verticalCenter
            active: root.pending
            tones: root.tones
        }
        Label {
            x: 38; height: parent.height
            width: parent.width - x - 12 - (battery.visible ? battery.width + 6 : 0)
            color: root.tones.accent
            opacity: actions.confirmationOpacity
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            text: root.confirming ? (root.connected ? "Forget and disconnect?" : "Forget this device?")
                                  : root.pending ? root.stateSource.progress : root.status
        }
        BluetoothBattery {
            id: battery
            anchors.right: parent.right; anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            level: root.device && !root.confirming && !root.pending ? root.stateSource.battery(root.device) : null
        }
    }
    Label {
        width: parent.width
        visible: !!text
        text: root.stateSource.error
        wrapMode: Text.Wrap
        color: Style.config.theme.palette.red
    }
    Item {
        width: parent.width; height: 24
        Label { height: parent.height; text: "Type" }
        Label { anchors.right: parent.right; height: parent.height; text: root.kind; color: root.tones.ink }
    }
    Item {
        width: parent.width; height: 24
        visible: !!root.device?.address
        Label { id: address; height: parent.height; text: "Address" }
        Label {
            anchors.right: parent.right; anchors.rightMargin: 26
            height: parent.height; width: parent.width - address.width - 34
            horizontalAlignment: Text.AlignRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            text: root.device?.address ?? ""
            color: root.tones.ink
        }
        CopyButton {
            anchors.right: parent.right; anchors.rightMargin: -3
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            subject: "address"
            value: root.device?.address ?? ""
        }
    }
    Loader {
        id: profile
        width: parent.width
        active: root.visible && root.enabled && !!root.device?.connected
                && (root.device.icon ?? "").startsWith("audio-")
        readonly property var selector: item
        visible: (selector?.options?.length ?? 0) > 1
        enabled: !root.stateSource.busy && !root.confirming
        sourceComponent: BluetoothProfile {
            tones: root.tones
            profiles: root.stateSource.profiles
            address: root.device?.address ?? ""
        }
    }
    PanelButton {
        width: parent.width; height: 36
        visible: root.saved
        enabled: !root.stateSource.busy && !root.confirming && !root.device?.blocked && !root.changingProfile
        tones: root.tones
        label: root.device?.trusted ? "Untrust" : "Trust"
        labelOpacity: 0
        Accessible.role: Accessible.CheckBox
        Accessible.name: "Trusted"
        Accessible.checked: !!root.device?.trusted
        onActivated: {
            trust.animate = pointerActivation
            root.stateSource.request(root.device, root.device.trusted ? "untrust" : "trust")
        }
        Label { height: parent.height; text: "Trusted" }
        SwitchMark {
            id: trust
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right; anchors.rightMargin: 4
            tones: root.tones
            checked: !!root.device?.trusted
            pressed: false
        }
    }
    Rectangle { width: parent.width; height: 1; color: root.tones.line }
    ForgetActions {
        id: actions
        tones: root.tones
        readonly property bool ready: !!root.device && !root.changingProfile && !root.stateSource.busy
            && !root.stateSource.changing(root.device)
        readonly property string action: root.pairing ? "cancel" : root.connected ? "disconnect" : root.saved ? "connect" : "pair"
        showForget: root.saved
        canForget: ready && root.saved
        canAct: root.pairing || (ready && (!root.device.blocked || root.connected))
        primary: !root.connected && !root.pairing
        actionLabel: action.charAt(0).toUpperCase() + action.slice(1)
        onConfirmRequested: root.confirmRequested()
        onTriggered: forget => root.stateSource.request(root.device, forget ? "forget" : action)
    }
}

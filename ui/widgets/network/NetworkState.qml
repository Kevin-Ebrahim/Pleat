pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import Quickshell.Networking
import "../.."

WidgetState {
    id: root
    property var service: Networking
    readonly property var devices: service.devices.values
    readonly property var wifi: adapter(DeviceType.Wifi)
    readonly property var wired: adapter(DeviceType.Wired)
    readonly property var current: wifi?.networks.values.find(n => n.connected) ?? null
    readonly property bool wireless: !!wifi?.connected
    readonly property bool ethernet: !!wired?.connected
    readonly property bool radio: service.wifiEnabled
    readonly property bool canToggle: !!wifi?.nmManaged && service.wifiHardwareEnabled
    readonly property bool canBrowse: canToggle && radio && wifi.mode !== WifiDeviceMode.AccessPoint

    function adapter(type) {
        const matches = devices.filter(d => d.type === type)
        return matches.find(d => d.connected)
            ?? matches.find(d => type === DeviceType.Wired && d.nmManaged && d.hasLink)
            ?? matches.find(d => d.nmManaged) ?? matches[0] ?? null
    }

    function wifiIcon(signal) {
        return signal >= 0.60 ? "󰤨" : signal >= 0.50 ? "󰤥" : signal >= 0.40 ? "󰤢" : "󰤟"
    }

    function personal(network) {
        return [WifiSecurityType.WpaPsk, WifiSecurityType.Wpa2Psk, WifiSecurityType.Sae].includes(network.security)
    }

    function supported(network) {
        return network.known || personal(network) || network.security === WifiSecurityType.Open
    }

    function securityLabel(network) {
        if (network.known) return "Saved"
        if (network.security === WifiSecurityType.Open) return "Open"
        if (personal(network)) return "Secured"
        if ([WifiSecurityType.WpaEap, WifiSecurityType.Wpa2Eap, WifiSecurityType.Wpa3SuiteB192]
                .includes(network.security)) return "Enterprise"
        return "Other"
    }

    active: ethernet || wireless
    highlighted: active && !!spec.active_color
    symbol: ethernet ? "󰈀" : wireless ? wifiIcon(current?.signalStrength ?? 0) : "󰤮"
    data: ({
        connected: active, wifiEnabled: radio, wifiConnected: wireless, ethernetConnected: ethernet,
        strength: current ? Math.round(current.signalStrength * 100) : null,
        linkSpeed: ethernet ? wired.linkSpeed : null
    })
    panel: Component { NetworkPanel { stateSource: root } }

    // Never optimistically mark a link connected. NetworkManager can reject
    // a request or the adapter can disappear while authorisation is pending.
    property string operation: ""
    property var target: null
    property var adapterInUse: null
    property string error: ""
    readonly property bool busy: operation !== ""
    signal passwordNeeded(var network)

    function finish(message) {
        timeout.stop()
        operation = ""
        target = null
        adapterInUse = null
        error = message
    }

    function begin(action, object, device = object) {
        error = ""
        adapterInUse = device
        target = object
        operation = action
        timeout.restart()
    }

    // The Quickshell setter updates its cache before NetworkManager replies.
    // Write separately so radio remains an observation of the daemon.
    function toggleWifi() {
        if (busy || !canToggle || radioRequest.running) return
        begin(radio ? "disable" : "enable", wifi)
        radioRequest.command = ["timeout", "8", "nmcli", "radio", "wifi", radio ? "off" : "on"]
        radioRequest.running = true
    }

    property Process radioRequest: Process {
        onExited: code => {
            if (root.operation !== "enable" && root.operation !== "disable") return
            if (code !== 0) root.finish("Wi-Fi toggle failed")
            else if (root.radio === (root.operation === "enable")) root.finish("")
        }
    }

    function join(network, password = "") {
        if (busy || !network || network.connected || network.stateChanging) return
        if (network === wired?.network) {
            if (!wired.nmManaged || !wired.hasLink) return
        } else {
            if (!canBrowse || !wifi.networks.values.includes(network) || !supported(network)) return
            if (personal(network) && !network.known && !password) {
                passwordNeeded(network)
                return
            }
        }
        begin("connect", network, network === wired?.network ? wired : wifi)
        if (password && personal(network)) network.connectWithPsk(password)
        else network.connect()
    }

    function leave(device) {
        if (busy || !device?.connected || !device.nmManaged) return
        begin("disconnect", device)
        device.disconnect()
    }

    onRadioChanged: {
        if (!radioRequest.running && operation === (radio ? "enable" : "disable")) finish("")
    }
    property Connections carrier: Connections {
        target: root.operation === "connect" && root.adapterInUse?.type === DeviceType.Wired
                ? root.adapterInUse : null
        function onHasLinkChanged() {
            if (!root.adapterInUse?.hasLink) root.finish("Ethernet cable unplugged")
        }
    }
    property Connections confirmation: Connections {
        target: root.target
        function onConnectedChanged() {
            if (root.target && root.operation === (root.target.connected ? "connect" : "disconnect"))
                root.finish("")
        }
    }
    onTargetChanged: if (!target && busy) finish("Connection unavailable")
    onDevicesChanged: if (busy && !devices.includes(adapterInUse)) finish("Adapter disconnected")
    onRefresh: if (!busy) error = ""

    property Connections failure: Connections {
        target: root.operation === "connect" ? root.target : null
        function onConnectionFailed(reason) {
            const network = root.target
            if (reason === ConnectionFailReason.NoSecrets && network && root.personal(network)) {
                root.finish("Check the Wi-Fi password")
                root.passwordNeeded(network)
            } else {
                root.finish(reason === ConnectionFailReason.WifiNetworkLost
                            ? "Network out of range" : "Connection failed")
            }
        }
    }
    property Timer timeout: Timer {
        interval: root.operation === "connect" ? 45000 : 10000
        onTriggered: root.finish("Network request timed out")
    }
}

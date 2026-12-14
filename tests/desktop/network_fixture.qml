import QtQuick
import Quickshell.Networking

QtObject {
    id: root
    property bool wifiEnabled: true
    property bool wifiHardwareEnabled: true
    property int backend: NetworkBackendType.NetworkManager
    property int connectivity: NetworkConnectivity.Full
    property var devices: ({values: [wifi, wired]})

    component Link: QtObject {
        property string name
        property real signalStrength
        property bool connected: false
        property bool known: false
        property bool stateChanging: false
        property int security: WifiSecurityType.Wpa2Psk
        property int attempts: 0
        property int passwords: 0
        signal connectionFailed(int reason)
        function connect() { attempts++ }
        function connectWithPsk(key) { if (key) passwords++ }
    }
    property Link home: Link { name: "Studio 5G"; connected: true; known: true; signalStrength: 0.88 }
    property Link saved: Link { name: "Workshop"; known: true; signalStrength: 0.69 }
    property Link guest: Link { name: "Guest"; security: WifiSecurityType.Open; signalStrength: 0.81 }
    property Link secure: Link { name: "Terrace"; signalStrength: 0.54 }
    property Link office: Link { name: "Campus"; security: WifiSecurityType.Wpa2Eap; signalStrength: 0.42 }
    property Link cafe: Link { name: "Cafe"; signalStrength: 0.97 }
    property Link loft: Link { name: "Loft"; signalStrength: 0.92 }
    property Link cable: Link { name: "Ethernet"; known: true }
    property QtObject wifi: QtObject {
        property string name: "test-wifi"
        property int type: DeviceType.Wifi
        property bool nmManaged: true
        property bool scannerEnabled: false
        property int mode: WifiDeviceMode.Station
        property var networks: ({values: [root.guest, root.home, root.office, root.secure, root.saved]})
        property bool connected: networks.values.some(n => n.connected)
        function disconnect() { for (const n of networks.values) n.connected = false }
    }
    property QtObject wired: QtObject {
        property string name: "test-wired"
        property int type: DeviceType.Wired
        property bool nmManaged: true
        property bool hasLink: false
        // Quickshell can keep the wired network object alive without a cable.
        property var network: root.cable
        property bool connected: root.cable.connected
        property int linkSpeed: 1000
        function disconnect() { root.cable.connected = false }
    }
}

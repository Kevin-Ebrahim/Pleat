import QtQuick
import Quickshell.Bluetooth

QtObject {
    id: root
    property var defaultAdapter: radio
    property var adapters: ({values: defaultAdapter ? [defaultAdapter] : []})
    property QtObject radio: QtObject {
        property string dbusPath: "/org/bluez/hci3"
        property bool enabled: true
        property int state: enabled ? BluetoothAdapterState.Enabled : BluetoothAdapterState.Disabled
        property bool delayedScan: false
        property int scansStarted: 0
        onDiscoveringChanged: if (discovering) ++scansStarted
        property bool discovering: false
        Behavior on discovering {
            enabled: root.radio.delayedScan && !root.radio.discovering
            SequentialAnimation {
                PauseAnimation { duration: 100 }
                PropertyAction {}
            }
        }
        property var devices: ({values: [root.pad, root.speaker, root.headphones, root.keyboard]})
    }
    component Device: QtObject {
        readonly property string dbusPath: root.radio.dbusPath + "/dev_" + address.replace(/:/g, "_")
        property string name
        property string address: "00:00:00:00:00:01"
        property string icon
        property bool paired: false
        property bool pairing: false
        property bool bonded: false
        property bool trusted: false
        property bool blocked: false
        property bool connected: false
        property int state: connected ? BluetoothDeviceState.Connected : BluetoothDeviceState.Disconnected
        property bool batteryAvailable: false
        property real battery: 0
        property string lastAction: ""
        function connect() { lastAction = "connect"; state = BluetoothDeviceState.Connecting }
        function disconnect() { lastAction = "disconnect"; state = BluetoothDeviceState.Disconnecting }
        function pair() { lastAction = "pair"; pairing = true }
        function cancelPair() { lastAction = "cancel"; pairing = false }
        function forget() { lastAction = "forget" }
    }
    property Device headphones: Device {
        name: "Studio Headphones"; icon: "audio-headphones"
        paired: true; connected: true; trusted: true; batteryAvailable: true; battery: 0.84
    }
    property Device keyboard: Device {
        name: "Mechanical Keyboard"; icon: "input-keyboard"
        address: "00:00:00:00:00:02"; paired: true
    }
    property Device speaker: Device {
        name: "Desk Speaker"; icon: "audio-speakers"; address: "00:00:00:00:00:03"
    }
    property Device pad: Device {
        name: "Gamepad"; icon: "input-gaming"; address: "00:00:00:00:00:04"
    }
    property Device phone: Device {
        name: "Phone"; icon: "phone"; address: "00:00:00:00:00:05"
    }
}

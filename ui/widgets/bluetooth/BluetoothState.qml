pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Bluetooth
import Quickshell.Io
import "../.."

WidgetState {
    id: root
    property var service: BluetoothService.backend
    readonly property var adapter: service?.defaultAdapter ?? null
    readonly property bool powered: !!adapter?.enabled
    readonly property bool blocked: hardwareBlocked || canRecover || adapter?.state === BluetoothAdapterState.Blocked
    readonly property bool switching: adapter?.state === BluetoothAdapterState.Enabling
                                     || adapter?.state === BluetoothAdapterState.Disabling
    // Omarchy blocks all controllers together, so use it only for a
    // single radio or to bring back one that vanished after rfkill.
    readonly property int adapterCount: service?.adapters.values.length ?? -1
    property bool hadSingleAdapter: false
    onAdapterCountChanged: if (adapterCount !== 0) hadSingleAdapter = adapterCount === 1
    readonly property bool hasHelper: spec.power_command?.[0] === "omarchy-bluetooth-power"
    readonly property bool useHelper: hasHelper
        && (adapter ? adapterCount === 1 : adapterCount === 0 && hadSingleAdapter)
    readonly property bool canRecover: hasHelper && !adapter && adapterCount <= 0 && recoveryId !== ""
    readonly property bool canPower: !switching && !hardwareBlocked
        && (adapter ? useHelper || !blocked : canRecover || (useHelper && !switches.running))
    readonly property var devices: adapter?.devices.values ?? []
    readonly property var connected: powered ? devices.filter(d => d.connected) : []
    readonly property bool discovering: powered && !!adapter?.discovering

    function saved(device) {
        return device.paired || device.bonded
    }

    function battery(device) {
        return device.connected && device.batteryAvailable ? Math.round(device.battery * 100) : null
    }

    function changing(device) {
        return device.pairing || device.state === BluetoothDeviceState.Connecting
                              || device.state === BluetoothDeviceState.Disconnecting
    }

    active: connected.length > 0
    highlighted: active && !!spec.active_color
    symbol: !powered ? "󰂲" : active ? "󰂱" : "󰂯"
    data: {
        const readings = connected.map(battery).filter(value => value !== null)
        return {
            available: !!adapter, powered, blocked, discovering, connected: active,
            connectedCount: connected.length, pairedCount: devices.filter(saved).length,
            battery: readings.length ? Math.min(...readings) : null
        }
    }
    panel: Component { BluetoothPanel { stateSource: root } }

    readonly property BluetoothProfileState profiles: BluetoothProfileState {}
    property string operation: ""
    property string requestedName: ""
    signal renamed()
    property var target: null
    property string error: ""
    readonly property bool busy: operation !== ""
    readonly property bool powering: operation === "on" || operation === "off" || operation === "unblock"
    readonly property string progress: ({
        on: "Turning on…", off: "Turning off…", unblock: "Unblocking…", connect: "Connecting…",
        disconnect: "Disconnecting…", pair: "Pairing…", cancel: "Cancelling…",
        forget: "Forgetting…", rename: "Renaming…", trust: "Trusting…", untrust: "Removing trust…"
    })[operation] ?? ""

    function begin(action, device = null) {
        error = ""
        target = device
        operation = action
        deadline.restart()
    }

    function finish(message = "") {
        const renamedDevice = operation === "rename" && !message
        deadline.stop()
        operation = ""
        target = null
        error = message
        if (command.running) command.running = false
        if (renamedDevice) renamed()
    }

    // BlueZ owns the reported state. Quickshell's writable enabled and trusted
    // properties change locally even if the D-Bus write is later refused.
    function setProperty(path, iface, key, value) {
        command.exec(["gdbus", "call", "--system", "--timeout", "8", "--dest", "org.bluez",
                      "--object-path", path, "--method", "org.freedesktop.DBus.Properties.Set",
                      "org.bluez." + iface, key, "<" + JSON.stringify(value) + ">"])
    }

    function rename(device, name) {
        const alias = name.trim()
        if (!powered || switching || busy || command.running || !devices.includes(device)
                || !saved(device) || changing(device) || !alias || alias === device.name) return
        requestedName = alias
        begin("rename", device)
        setProperty(device.dbusPath, "Device1", "Alias", alias)
    }

    // A saved platform block can hide the USB controller before BlueZ starts.
    // Only offer a specific soft-blocked switch, never a class-wide unblock.
    property string recoveryId: ""
    property bool hardwareBlocked: false
    property Process switches: Process {
        command: ["env", "LC_ALL=C", "rfkill", "--raw", "--noheadings", "--output", "ID,TYPE,SOFT,HARD"]
        stdout: StdioCollector { id: listing }
        onExited: code => {
            if (root.adapter) return
            const previous = root.recoveryId
            const radios = code === 0 ? listing.text.trim().split("\n").map(line => line.split(/\s+/))
                .filter(fields => fields[1] === "bluetooth") : []
            // Fresh switch data supersedes the remembered single-adapter fallback.
            if (radios.length) root.hadSingleAdapter = false
            root.hardwareBlocked = radios.some(fields => fields[3] === "blocked")
            const [id, , soft, hard] = radios.length === 1 ? radios[0] : []
            root.recoveryId = /^\d+$/.test(id) && soft === "blocked" && hard === "unblocked" ? id : ""
            if (root.operation !== "unblock") return
            if (root.canRecover && previous === root.recoveryId)
                root.command.exec(["rfkill", "unblock", previous])
            else root.finish(code === 0 ? "Bluetooth switches changed. Try again." : "Could not check Bluetooth switches.")
        }
    }

    property bool allowAdapterChange: false
    function togglePower() {
        if (busy || !canPower || command.running) return
        begin(canRecover ? "unblock" : powered ? "off" : "on")
        allowAdapterChange = canRecover || useHelper
        if (canRecover) switches.running = true
        else if (useHelper) command.exec(["timeout", "-k", "1", "12"].concat(spec.power_command, operation))
        else setProperty(adapter.dbusPath, "Adapter1", "Powered", !powered)
    }

    function request(device, action) {
        if (!powered || switching || !devices.includes(device)) return
        if (action === "cancel") {
            if (operation !== "pair" || target !== device || !device.pairing) return
            begin("cancel", device)
            device.cancelPair()
            return
        }
        if (busy || command.running || changing(device)) return
        if (action === "forget" && saved(device)) {
            begin(action, device)
            device.forget()
        } else if (action === "disconnect" && device.connected) {
            begin(action, device)
            device.disconnect()
        } else if (device.blocked) {
            return
        } else if (action === "connect" && !device.connected && saved(device)) {
            begin(action, device)
            device.connect()
        } else if (action === "pair" && !saved(device)) {
            begin(action, device)
            device.pair()
        } else if (saved(device) && action === (device.trusted ? "untrust" : "trust")) {
            begin(action, device)
            setProperty(device.dbusPath, "Device1", "Trusted", action === "trust")
        }
    }

    function checkCommand() {
        if (command.running) return
        if (operation === "unblock") {
            // A controller may return powered off if BlueZ AutoEnable is disabled.
            if (adapter) finish()
        } else if (operation === "rename" && target?.name === requestedName) finish()
        else if (powering && powered === (operation === "on")) finish()
        else if ((operation === "trust" || operation === "untrust")
                 && target?.trusted === (operation === "trust")) finish()
    }

    property Process command: Process {
        onExited: code => {
            if (!root.powering && !["trust", "untrust", "rename"].includes(root.operation)) return
            if (code !== 0) root.finish(root.powering ? "Power change failed"
                : root.operation === "rename" ? "Rename failed" : "Trust change failed")
            else root.checkCommand()
        }
    }
    onRefresh: {
        if (busy) return
        error = ""
        recoveryId = ""
        if (!adapter) switches.running = true
    }
    onAdapterChanged: {
        recoveryId = ""
        hardwareBlocked = false
        if (powering && allowAdapterChange) checkCommand()
        else if (busy) finish("Adapter changed")
    }
    onPoweredChanged: {
        if (powering) checkCommand()
        else if (busy && !powered) finish("Bluetooth turned off")
    }
    onDevicesChanged: {
        if (target && !devices.includes(target))
            finish(operation === "forget" ? "" : "Device unavailable")
    }
    onTargetChanged: if (!target && busy && !powering)
        finish(operation === "forget" ? "" : "Device unavailable")

    property Connections responses: Connections {
        target: root.target
        function onNameChanged() { root.checkCommand() }
        function onTrustedChanged() { root.checkCommand() }
        function onStateChanged() {
            const state = root.target?.state
            if (root.operation === "connect" && state === BluetoothDeviceState.Disconnected)
                root.finish("Connection failed")
            else if (root.operation === "disconnect" && state === BluetoothDeviceState.Connected)
                root.finish("Disconnect failed")
        }
        function onConnectedChanged() {
            if (root.operation === (root.target?.connected ? "connect" : "disconnect")) root.finish()
        }
        function onPairedChanged() {
            if (root.operation === "pair" && root.target?.paired) root.finish()
            else if (root.operation === "forget" && !root.target?.paired) root.finish()
        }
        function onPairingChanged() {
            if (root.target?.pairing) return
            if (root.operation === "cancel") root.finish()
            else if (root.operation === "pair") root.finish(root.target?.paired ? "" : "Pairing failed")
        }
    }
    property Timer deadline: Timer {
        interval: root.operation === "pair" ? 90000 : root.operation === "connect" ? 30000 : 15000
        onTriggered: {
            if (root.operation === "pair" && root.target?.pairing) root.target.cancelPair()
            root.finish("Request timed out")
        }
    }
}

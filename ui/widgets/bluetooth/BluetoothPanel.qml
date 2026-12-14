pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Bluetooth
import "../.."
import "../../components/DeviceList.js" as DeviceList

Item {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    readonly property var adapter: stateSource.adapter
    readonly property bool ready: stateSource.powered && !stateSource.switching
    readonly property string unavailableMessage: {
        if (stateSource.hardwareBlocked) return "Clear the hardware block to enable Bluetooth."
        if (stateSource.error) return stateSource.error
        if (!adapter && !stateSource.canPower) return "No Bluetooth adapter found."
        if (stateSource.blocked && !stateSource.canPower) return "Bluetooth is blocked by rfkill."
        if (stateSource.switching || stateSource.powering) return ""
        return stateSource.canRecover ? "Turn on Bluetooth to unblock the radio." : "Turn on Bluetooth to see devices."
    }
    readonly property var available: ready ? stateSource.devices : []
    property var devices: []
    property var selected: null
    property bool confirming: false
    property real confirmationOpacity: 1
    onConfirmingChanged: if (!confirming) confirmation.complete()
    NumberAnimation {
        id: confirmation
        target: root; property: "confirmationOpacity"; from: 0; to: 1
        duration: Style.reduced ? Style.feedbackMs : Style.confirmationMs
        onDurationChanged: complete()
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
    readonly property bool saved: !!selected && stateSource.saved(selected)
    readonly property bool pairing: stateSource.operation === "pair" && selected === stateSource.target
    readonly property string message: stateSource.error || stateSource.progress
    property real progress: 1
    readonly property real slide: (Style.reduced ? 0 : selected ? 6 : -6) * (1 - progress)
    NumberAnimation {
        id: navigation
        target: root; property: "progress"; to: 1
        duration: !root.enabled || root.tones.motionEnabled === false ? 0
            : Style.reduced ? Style.feedbackMs : Style.navigationMs
        onDurationChanged: complete()
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
    function navigate(byPointer) {
        if (!byPointer || !navigation.duration) {
            navigation.complete()
            return
        }
        if (navigation.running) navigation.stop()
        else progress = 0
        navigation.start()
    }

    implicitHeight: content.implicitHeight
    Behavior on implicitHeight {
        enabled: root.visible && root.enabled && !Style.reduced && root.stateSource.spec.popup?.duration !== 0
        NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
    }

    function deviceName(device) {
        return device.name || device.deviceName || device.address || "Unknown device"
    }
    function deviceIcon(device) {
        switch (device.icon) {
        case "audio-headset":
        case "audio-headphones": return "󰋋"
        case "audio-card":
        case "audio-speakers": return "󰓃"
        case "input-keyboard": return "󰌌"
        case "input-mouse": return "󰍽"
        case "input-gaming": return "󰊴"
        case "phone": return "󰄜"
        case "computer": return "󰌢"
        default: return "󰂯"
        }
    }
    function status(device, compact = false) {
        if (device.blocked) return "Blocked"
        if (device.pairing) return "Pairing…"
        if (device.state === BluetoothDeviceState.Connecting) return "Connecting…"
        if (device.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…"
        if (!device.connected) return stateSource.saved(device) ? "Paired" : "Nearby"
        const battery = stateSource.battery(device)
        if (battery === null) return "Connected"
        return (compact ? "" : "Connected · ") + battery + "%"
    }
    function rank(device) {
        return device.connected ? 0 : stateSource.saved(device) ? 1 : 2
    }
    onAvailableChanged: {
        devices = DeviceList.update(devices, available, (a, b) =>
            rank(a) - rank(b) || deviceName(a).localeCompare(deviceName(b)))
        if (selected && !devices.includes(selected)) {
            navigation.complete()
            selected = null
            picker.reset()
        }
    }
    onSelectedChanged: confirming = false
    onTonesChanged: if (tones.motionEnabled === false) confirmation.complete()
    Component.onCompleted: if (stateSource.target) selected = stateSource.target
    function select(device, byPointer = false) {
        if ((stateSource.busy && device !== stateSource.target) || !devices.includes(device)) return
        stopScan()
        stateSource.error = ""
        selected = device
        navigate(byPointer)
        if (primary.enabled) primary.forceActiveFocus()
        else back.forceActiveFocus()
    }
    function goBack(byPointer = false) {
        if (confirming) {
            confirming = false
            forget.forceActiveFocus()
        } else {
            stateSource.error = ""
            selected = null
            navigate(byPointer)
            picker.focusResults()
        }
    }

    readonly property bool scanning: BluetoothService.owner === root
    function startScan() {
        if (!enabled || !ready || stateSource.busy) return
        stateSource.error = ""
        BluetoothService.start(root)
    }
    function stopScan() { BluetoothService.stop(root) }
    onEnabledChanged: if (!enabled) {
        stopScan()
        confirming = false
    }
    onAdapterChanged: if (scanning) stopScan()
    onReadyChanged: if (!ready && scanning) stopScan()
    Component.onDestruction: if (scanning) stopScan()
    component Note: Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: root.tones.family
        font.pixelSize: 13
        color: root.tones.muted
    }

    Column {
        id: content
        width: parent.width
        spacing: 12
        RadioToggle {
            width: parent.width
            tones: root.tones
            icon: root.stateSource.symbol
            fallback: "BT"
            checked: root.stateSource.powered
            enabled: root.stateSource.canPower
            busy: root.stateSource.busy
            label: root.stateSource.hardwareBlocked ? "Blocked"
                : !root.adapter && !root.stateSource.canPower ? "Unavailable" : root.stateSource.powering ? root.stateSource.progress
                : root.stateSource.switching ? "Switching…" : root.stateSource.canRecover ? "Blocked" : !checked ? "Off"
                : root.stateSource.active ? root.stateSource.connected.length + " connected" : "On"
            Accessible.name: "Bluetooth"
            onToggled: {
                root.stopScan()
                root.stateSource.togglePower()
            }
        }
        Note {
            visible: !root.ready
            text: root.unavailableMessage
        }
        Rectangle {
            visible: root.ready
            width: parent.width; height: 1
            color: root.tones.line
        }
        Item {
            visible: picker.visible
            opacity: root.progress
            width: parent.width; height: 30
            Note {
                width: scanButton.x - 6
                anchors.verticalCenter: parent.verticalCenter
                color: root.message || root.scanning ? root.tones.accent : root.tones.muted
                text: root.message || (root.stateSource.discovering ? "Scanning…" : root.scanning ? "Starting…" : "Devices")
            }
            PanelButton {
                id: scanButton
                anchors.right: parent.right
                label: root.scanning ? "Stop" : "Scan"
                tones: root.tones
                enabled: !root.stateSource.busy && (root.scanning || (!BluetoothService.busy && !root.stateSource.discovering))
                onActivated: root.scanning ? root.stopScan() : root.startScan()
            }
        }
        SearchList {
            id: picker
            opacity: root.progress
            width: parent.width
            visible: root.ready && !root.selected
            enabled: !root.stateSource.busy || !!root.stateSource.target
            entries: root.devices
            labelFor: root.deviceName
            hint: "Search devices"
            emptyMessage: root.scanning || root.stateSource.discovering ? "Looking for devices…" : "Scan to find nearby devices."
            tones: root.tones
            onChosen: device => root.select(device)
            delegate: DeviceRow {
                contentOffset: root.slide
                tones: root.tones
                icon: root.deviceIcon(entry)
                fallback: "BT"
                label: root.deviceName(entry)
                status: root.status(entry, width < 250)
                enabled: !root.stateSource.busy || entry === root.stateSource.target
                highlighted: connected
                connected: entry.connected
                onActivated: pointerActivation ? root.select(entry, true) : picker.chosen(entry)
            }
        }
        Column {
            visible: root.ready && !!root.selected
            opacity: root.progress
            width: parent.width
            spacing: 10
            Keys.onEscapePressed: root.goBack()
            Rectangle {
                width: parent.width
                height: info.implicitHeight + 24
                radius: 12
                color: Qt.alpha(root.tones.accent, 0.12)
                Column {
                    id: info
                    transform: Translate { x: root.slide }
                    x: 12; y: 12
                    width: parent.width - 24
                    spacing: 6
                    Note {
                        text: root.selected ? root.deviceName(root.selected) : ""
                        color: root.tones.ink
                        font.bold: true
                        font.pixelSize: 15
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }
                    Note {
                        text: root.selected?.address ?? ""
                        font.pixelSize: 12
                    }
                    Note {
                        opacity: root.confirmationOpacity
                        text: root.confirming ? "Forget this device?" : root.message || (root.selected ? root.status(root.selected) : "")
                        color: root.tones.accent
                    }
                }
            }
            Item {
                visible: root.saved && !root.confirming
                width: parent.width; height: 30
                PanelButton {
                    id: forget
                    label: "Forget…"
                    tones: root.tones
                    enabled: !root.stateSource.busy
                    onActivated: {
                        navigation.complete()
                        root.confirming = true
                        if (forget.pointerActivation && root.tones.motionEnabled !== false)
                            confirmation.start()
                        back.forceActiveFocus()
                    }
                }
                PanelButton {
                    anchors.right: parent.right
                    tones: root.tones
                    label: root.selected?.trusted ? "Untrust" : "Trust"
                    enabled: !root.stateSource.busy && !root.selected?.blocked
                    onActivated: root.stateSource.request(root.selected, root.selected.trusted ? "untrust" : "trust")
                }
            }
            Item {
                width: parent.width; height: 30
                PanelButton {
                    id: back
                    labelOpacity: root.confirmationOpacity
                    label: root.confirming ? "Keep" : "Back"
                    tones: root.tones
                    onActivated: root.goBack(back.pointerActivation)
                }
                PanelButton {
                    id: primary
                    labelOpacity: root.confirmationOpacity
                    anchors.right: parent.right
                    tones: root.tones
                    primary: true
                    readonly property string action: root.confirming ? "forget" : root.pairing ? "cancel"
                        : root.selected?.connected ? "disconnect" : root.saved ? "connect" : "pair"
                    label: action.charAt(0).toUpperCase() + action.slice(1)
                    enabled: !!root.selected && (root.pairing || (!root.stateSource.busy
                        && !root.stateSource.changing(root.selected)
                        && (root.confirming || !root.selected.blocked || root.selected.connected)))
                    onActivated: {
                        const requested = action
                        root.confirming = false
                        root.stateSource.request(root.selected, requested)
                    }
                }
            }
        }
    }
}

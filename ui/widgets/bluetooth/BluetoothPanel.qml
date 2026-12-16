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
    readonly property bool powerPending: stateSource.switching || stateSource.powering
    readonly property string unavailableMessage: {
        if (stateSource.hardwareBlocked) return "Clear the hardware block to enable Bluetooth."
        if (stateSource.error) return stateSource.error
        if (powerPending) return ""
        if (!adapter && !stateSource.canPower) return "No Bluetooth adapter found."
        if (stateSource.blocked && !stateSource.canPower) return "Bluetooth is blocked by rfkill."
        return stateSource.canRecover ? "Turn on Bluetooth to unblock the radio." : "Turn on Bluetooth to see devices."
    }
    readonly property var available: ready ? stateSource.devices : []
    property var devices: []
    property var selected: null
    readonly property var known: devices.filter(d => d.connected || stateSource.saved(d))
    readonly property var nearby: devices.filter(d => !d.connected && !stateSource.saved(d))
    property bool finding: false
    property bool searching: false
    property bool editing: false
    property bool forward: true
    readonly property bool home: !finding && !selected
    readonly property bool canRename: detail.saved && !detail.confirming
    property real progress: 1
    readonly property real slide: (Style.reduced ? 0 : forward ? 6 : -6) * (1 - progress)
    NumberAnimation {
        id: navigation
        target: root; property: "progress"; to: 1
        duration: !root.enabled || root.tones.motionEnabled === false ? 0
            : Style.reduced ? Style.feedbackMs : Style.navigationMs
        onDurationChanged: complete()
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
    function navigate(byPointer, next = true) {
        forward = next
        if (!byPointer || !navigation.duration) {
            navigation.complete()
            resize.complete()
            return
        }
        if (navigation.running) navigation.stop()
        else progress = 0
        navigation.start()
    }

    implicitHeight: content.implicitHeight
    Behavior on implicitHeight {
        enabled: navigation.running && !Style.reduced
        NumberAnimation { id: resize; duration: Style.navigationMs; easing.type: Easing.OutCubic }
    }

    function deviceName(device) {
        return device.name || device.deviceName || device.address || "Unknown device"
    }
    function deviceType(device) {
        switch (device.icon) {
        case "audio-headset": return ["󰋋", "Headset"]
        case "audio-headphones": return ["󰋋", "Headphones"]
        case "audio-card":
        case "audio-speakers": return ["󰓃", "Speaker"]
        case "input-keyboard": return ["󰌌", "Keyboard"]
        case "input-mouse": return ["󰍽", "Mouse"]
        case "input-gaming": return ["󰊴", "Game controller"]
        case "phone": return ["󰄜", "Phone"]
        case "computer": return ["󰌢", "Computer"]
        default: return ["󰂯", "Bluetooth device"]
        }
    }
    function status(device) {
        if (device.blocked) return "Blocked"
        if (device.pairing) return "Pairing…"
        if (device.state === BluetoothDeviceState.Connecting) return "Connecting…"
        if (device.state === BluetoothDeviceState.Disconnecting) return "Disconnecting…"
        if (!device.connected) return stateSource.saved(device) ? "Paired" : "Nearby"
        return "Connected"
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
    onSelectedChanged: editing = false
    onCanRenameChanged: if (!canRename) editing = false
    Component.onCompleted: if (stateSource.target) selected = stateSource.target
    function select(device, byPointer = false) {
        if ((stateSource.busy && device !== stateSource.target) || !devices.includes(device)) return
        stopScan()
        stateSource.error = ""
        selected = device
        navigate(byPointer)
        forceActiveFocus()
    }
    function goBack(byPointer = false) {
        if (detail.confirming) {
            detail.cancelForget()
            return
        }
        stateSource.error = ""
        forceActiveFocus()
        if (editing) {
            editing = false
        } else if (selected) {
            if (finding && (detail.saved || selected.connected)) {
                finding = false
                picker.reset()
            }
            selected = null
            navigate(byPointer, false)
            if (!byPointer) picker.focusResults()
        } else {
            stopScan()
            if (finding) navigate(byPointer, false)
            finding = searching = false
            picker.reset()
        }
    }
    function handleEscape(event) {
        if (!home || searching) goBack()
        else event.accepted = false
    }
    Keys.onEscapePressed: event => handleEscape(event)
    function saveName() {
        if (editing && selected) stateSource.rename(selected, aliasField.input.text)
    }
    Connections {
        target: root.stateSource
        function onRenamed() {
            root.editing = false
            root.forceActiveFocus()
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
        editing = false
    }
    onAdapterChanged: if (scanning) stopScan()
    onReadyChanged: if (!ready) {
        if (scanning) stopScan()
        finding = searching = false
        picker.reset()
    }
    Component.onDestruction: if (scanning) stopScan()
    component Note: Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: root.tones.family
        font.pixelSize: 13
        color: root.tones.muted
    }

    readonly property Component panelHeader: Component {
        Item {
            Keys.onEscapePressed: event => root.handleEscape(event)
            PanelIconButton {
                x: -8
                visible: !root.home
                tones: root.tones
                label: root.editing ? "Cancel rename" : "Back"
                icon: "󰅁"
                fallback: "‹"
                size: 22
                onActivated: root.goBack(pointerActivation)
            }
            Text {
                x: root.home ? 0 : 29
                width: parent.width - x - (action.visible ? 28 : 0)
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.selected ? root.deviceName(root.selected) : root.finding ? "Pair new device" : root.stateSource.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                color: root.tones.ink
            }
            PanelIconButton {
                id: action
                anchors.right: parent.right
                anchors.rightMargin: -10
                visible: root.selected ? root.canRename : root.home && (root.searching || root.known.length >= 4)
                enabled: !root.stateSource.busy && !detail.changingProfile
                    && (!root.editing || (!!aliasField.input.text.trim() && aliasField.input.text.trim() !== root.selected?.name))
                tones: root.tones
                label: root.selected ? root.editing ? "Save name" : "Rename" : root.searching ? "Close search" : "Search devices"
                icon: root.selected ? root.editing ? "󰄬" : "󰏫" : root.searching ? "󰅖" : "󰍉"
                fallback: root.selected ? root.editing ? "✓" : "✎" : root.searching ? "×" : "⌕"
                onActivated: {
                    if (root.editing) root.saveName()
                    else if (root.selected) {
                        root.editing = true
                        aliasField.input.text = root.deviceName(root.selected)
                        aliasField.input.forceActiveFocus()
                        aliasField.input.selectAll()
                    } else if (root.searching) root.goBack()
                    else {
                        root.searching = true
                        picker.searchField.input.forceActiveFocus()
                    }
                }
            }
        }
    }
    component Chevron: Glyph {
        anchors.right: parent.right; anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        icon: "󰅂"
        fallback: "›"
        family: root.tones.family
        size: 16
        tint: root.tones.muted
    }

    Column {
        id: content
        width: parent.width
        opacity: root.progress
        transform: Translate { x: root.slide }
        spacing: 9
        RadioToggle {
            visible: root.home
            width: parent.width
            tones: root.tones
            icon: root.stateSource.symbol
            fallback: "BT"
            checked: root.stateSource.powered
            enabled: root.stateSource.canPower || (root.powerPending && !root.stateSource.hardwareBlocked)
            busy: root.stateSource.busy || root.stateSource.switching
            label: root.stateSource.hardwareBlocked ? "Blocked"
                : root.stateSource.powering ? root.stateSource.progress : root.stateSource.switching ? "Switching…"
                : !root.adapter && !root.stateSource.canPower ? "Unavailable" : root.stateSource.canRecover ? "Blocked" : !checked ? "Off"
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
            visible: root.home && root.ready
            width: parent.width; height: 1
            color: root.tones.line
        }
        Note {
            visible: root.ready && !root.selected && !!text
            text: root.stateSource.error
            color: Style.config.theme.palette.red
        }
        Item {
            visible: root.finding && !root.selected
            width: parent.width; height: 30
            Spinner {
                id: scanSpinner
                anchors.verticalCenter: parent.verticalCenter
                tones: root.tones
                active: root.scanning || root.stateSource.discovering
            }
            Note {
                x: scanSpinner.active ? 23 : 0
                width: scanButton.x - x - 6
                anchors.verticalCenter: parent.verticalCenter
                text: root.stateSource.discovering ? "Scanning…" : root.scanning ? "Starting…" : "Nearby devices"
            }
            PanelButton {
                id: scanButton
                anchors.right: parent.right
                label: root.scanning ? "Stop" : "Scan again"
                tones: root.tones
                enabled: !root.stateSource.busy && (root.scanning || (!BluetoothService.busy && !root.stateSource.discovering))
                onActivated: root.scanning ? root.stopScan() : root.startScan()
            }
        }
        SearchList {
            id: picker
            width: parent.width
            visible: root.ready && !root.selected
            entries: root.finding ? root.nearby : root.known
            showSearch: root.finding || root.searching
            rowHeight: 44
            rowSpacing: 6
            labelFor: root.deviceName
            hint: "Search devices"
            emptyMessage: !root.finding ? "No paired devices" : root.scanning || root.stateSource.discovering
                ? "Looking for devices…" : "Put your device in pairing mode and scan again."
            widget: root.stateSource
            onChosen: device => root.select(device)
            delegate: DeviceRow {
                hoverEnabled: picker.hoverEnabled
                onPressed: picker.stopScroll()
                id: row
                height: picker.rowHeight
                tones: root.tones
                icon: root.deviceType(entry)[0]
                fallback: "BT"
                label: root.deviceName(entry)
                status: root.status(entry)
                enabled: !root.stateSource.busy || entry === root.stateSource.target
                highlighted: connected
                connected: entry.connected
                trailingSpace: 34 + actions.width
                Behavior on color {
                    enabled: root.tones.motionEnabled && !row.activeFocus
                    ColorAnimation { duration: Style.feedbackMs }
                }
                onActivated: root.select(entry, pointerActivation)
                Chevron {}
                Row {
                    id: actions
                    anchors.right: parent.right; anchors.rightMargin: 32
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property bool pending: row.entry === root.stateSource.target || root.stateSource.changing(row.entry)
                    Spinner { active: actions.pending; visible: active; tones: root.tones }
                    BluetoothBattery {
                        id: reading
                        tones: root.tones
                        level: actions.pending ? null : root.stateSource.battery(row.entry)
                    }
                    Text {
                        visible: !actions.pending && !reading.visible && (row.connected || row.entry.blocked)
                        text: row.status
                        color: row.connected ? root.tones.accent : root.tones.muted
                        font.family: root.tones.family
                        font.pixelSize: 12
                    }
                    PanelButton {
                        visible: !root.finding && !row.connected && !row.entry.blocked && !actions.pending
                        tones: root.tones
                        width: 80; height: 28
                        label: "Connect"
                        Accessible.name: "Connect " + row.label
                        backgroundColor: Qt.alpha(tones.ink, 0.08)
                        onActivated: root.stateSource.request(row.entry, "connect")
                    }
                }
            }
        }
        Rectangle {
            visible: root.home && root.ready
            width: parent.width; height: 1
            color: root.tones.line
        }
        PanelButton {
            id: pairButton
            visible: root.home && root.ready
            readonly property bool pairing: root.stateSource.operation === "pair"
            enabled: !root.stateSource.busy || pairing
            width: parent.width; height: 36
            label: pairing ? "Pairing…" : "Pair new device"
            labelOpacity: 0
            tones: root.tones
            Glyph {
                x: 9; anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                visible: !pairButton.pairing
                icon: "󰐕"
                fallback: "+"
                tint: root.tones.accent
                size: 17
            }
            Spinner {
                x: 10; anchors.verticalCenter: parent.verticalCenter
                tones: root.tones
                active: pairButton.pairing
            }
            Text {
                x: 36; anchors.verticalCenter: parent.verticalCenter
                text: pairButton.label
                color: root.tones.accent
                font.family: root.tones.family
                font.pixelSize: 14
            }
            Chevron {}
            onActivated: {
                if (pairing) {
                    root.select(root.stateSource.target, pointerActivation)
                    return
                }
                picker.reset()
                root.searching = false
                root.finding = true
                root.startScan()
                root.navigate(pointerActivation)
                if (pointerActivation) root.forceActiveFocus()
                else picker.searchField.input.forceActiveFocus()
            }
        }
        PanelField {
            id: aliasField
            visible: root.editing
            enabled: !root.stateSource.busy
            width: parent.width
            hint: "Device name"
            tones: root.tones
            onAccepted: root.saveName()
        }
        BluetoothDetails {
            id: detail
            width: parent.width
            visible: root.ready && !!root.selected
            enabled: !root.editing
            stateSource: root.stateSource
            device: root.selected
            icon: device ? root.deviceType(device)[0] : ""
            kind: device ? root.deviceType(device)[1] : ""
            status: device ? root.status(device) : ""
            onConfirmRequested: navigation.complete()
        }
    }
}

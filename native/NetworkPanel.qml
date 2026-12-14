pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Networking
import "WifiScanner.js" as WifiScanner
import "DeviceList.js" as DeviceList

Item {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    readonly property var wifi: stateSource.wifi
    readonly property var wired: stateSource.wired
    readonly property var available: stateSource.canBrowse ? wifi.networks.values.filter(n => n.name && !n.connected) : []
    property var nearby: []
    onAvailableChanged: nearby = DeviceList.update(nearby, available, (a, b) =>
        Number(b.known) - Number(a.known) || b.signalStrength - a.signalStrength)
    readonly property string message: stateSource.error || ({
        enable: "Turning Wi-Fi on…", disable: "Turning Wi-Fi off…",
        connect: "Connecting…", disconnect: "Disconnecting…"
    })[stateSource.operation] || (!selected && stateSource.service.connectivity === NetworkConnectivity.Portal
                                  ? "Sign in via browser" : "")
    property var selected: null
    property bool needsPassword: false
    implicitHeight: content.implicitHeight
    Behavior on implicitHeight {
        enabled: root.visible && root.enabled && !Style.reduced && root.stateSource.spec.popup?.duration !== 0
        NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
    }

    readonly property var scanDevice: enabled && stateSource.canBrowse ? wifi : null
    property var releaseScan: null
    onScanDeviceChanged: {
        if (releaseScan) releaseScan()
        releaseScan = scanDevice ? WifiScanner.acquire(scanDevice) : null
    }
    Component.onDestruction: if (releaseScan) releaseScan()

    function select(network, retry = false) {
        if (stateSource.busy || !nearby.includes(network)) return
        if (!retry) stateSource.error = ""
        selected = network
        needsPassword = retry || (!network.known && stateSource.personal(network))
        password.input.clear()
        if (needsPassword) password.input.forceActiveFocus()
        else if (join.enabled) join.forceActiveFocus()
        else back.forceActiveFocus()
    }
    function clearSelection() {
        selected = null
        password.input.clear()
        needsPassword = false
    }
    function goBack() {
        stateSource.error = ""
        clearSelection()
        picker.focusResults()
    }
    onNearbyChanged: {
        if (selected && !nearby.includes(selected)) {
            picker.reset()
            clearSelection()
        }
    }
    onEnabledChanged: if (!enabled) password.input.clear()
    Connections {
        target: root.stateSource
        function onPasswordNeeded(network) {
            if (root.enabled) root.select(network, true)
        }
    }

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
        Note {
            visible: !root.wifi && !root.wired
            text: root.stateSource.service.backend === NetworkBackendType.None
                  ? "NetworkManager unavailable" : "No network adapters found"
        }
        LinkSummary {
            width: parent.width
            visible: !!root.wired && (root.wired.hasLink || root.stateSource.ethernet)
            device: root.wired
            title: "Ethernet"
            detail: !connected ? "Disconnected" : device.linkSpeed ? device.linkSpeed + " Mbps" : "Connected"
            busy: root.stateSource.busy || !device?.network || !!device?.network.stateChanging
            tones: root.tones
            onActivated: {
                if (connected) root.stateSource.leave(device)
                else root.stateSource.join(device.network)
            }
        }
        Note {
            visible: !!root.wired && !root.wired.hasLink && !root.stateSource.ethernet && !root.wifi && !root.message
            text: "Ethernet cable unplugged"
        }
        RadioToggle {
            width: parent.width
            visible: !!root.wifi
            enabled: root.stateSource.canToggle
            busy: root.stateSource.busy
            tones: root.tones
            checked: root.stateSource.radio
            label: "Wi-Fi"
            icon: checked ? "󰤨" : "󰤮"
            fallback: "W"
            onToggled: root.stateSource.toggleWifi()
        }
        Note {
            visible: !!root.wifi && !root.stateSource.canBrowse
            text: !root.wifi?.nmManaged ? "Wi-Fi is unmanaged"
                : !root.stateSource.service.wifiHardwareEnabled ? "Wi-Fi blocked by hardware"
                : !root.stateSource.radio ? "Wi-Fi is off" : "Hotspot active"
        }
        LinkSummary {
            width: parent.width
            visible: root.stateSource.wireless && root.stateSource.canBrowse
            device: root.wifi
            title: root.stateSource.current?.name || "Wi-Fi"
            detail: root.stateSource.current ? root.stateSource.data.strength + (width < 240 ? "%" : "% signal") : "Connected"
            busy: root.stateSource.busy || !!root.stateSource.current?.stateChanging
            tones: root.tones
            onActivated: root.stateSource.leave(device)
        }
        Note {
            visible: !root.stateSource.canBrowse && !!root.message
            color: root.tones.accent
            text: root.message
        }
        Rectangle {
            visible: root.stateSource.canBrowse
            width: parent.width; height: 1
            color: root.tones.line
        }
        Note {
            visible: picker.visible
            color: root.message ? root.tones.accent : root.tones.muted
            text: root.message || "Available networks"
        }
        SearchList {
            id: picker
            width: parent.width
            visible: root.stateSource.canBrowse && !root.selected
            enabled: !root.stateSource.busy
            entries: root.nearby
            hint: "Search Wi-Fi"
            emptyMessage: root.stateSource.wireless ? "No other networks nearby" : "No networks found"
            widget: root.stateSource
            onChosen: network => root.select(network)
            delegate: DeviceRow {
                scrolling: picker.scrolling
                onPressed: picker.stopScroll()
                tones: root.tones
                icon: root.stateSource.wifiIcon(entry.signalStrength)
                fallback: "W"
                label: entry.name
                status: root.stateSource.securityLabel(entry)
                highlighted: entry.known
                onActivated: picker.chosen(entry)
            }
        }
        Column {
            width: parent.width
            visible: !!root.selected
            spacing: 9
            Keys.onEscapePressed: root.goBack()
            Note {
                text: root.selected?.name ?? ""
                font.bold: true
                font.pixelSize: 15
                color: root.tones.ink
            }
            Note {
                color: root.message ? root.tones.accent : root.tones.muted
                text: {
                    if (!root.selected) return ""
                    if (root.message) return root.message
                    if (!root.stateSource.supported(root.selected))
                        return "Set up this network in NetworkManager first."
                    return Math.round(root.selected.signalStrength * 100) + "% signal  ·  "
                        + root.stateSource.securityLabel(root.selected)
                }
            }
            PanelField {
                id: password
                width: parent.width
                hint: "Wi-Fi password"
                secret: true
                visible: root.needsPassword
                enabled: !root.stateSource.busy
                tones: root.tones
                onAccepted: if (join.enabled) join.activated()
            }
            Item {
                width: parent.width; height: 32
                PanelButton {
                    id: back
                    label: "Back"
                    tones: root.tones
                    onActivated: root.goBack()
                }
                PanelButton {
                    id: join
                    anchors.right: parent.right
                    label: "Connect"
                    tones: root.tones
                    primary: true
                    visible: !!root.selected && root.stateSource.supported(root.selected)
                    enabled: visible && !root.stateSource.busy && !root.selected?.stateChanging
                             && (!root.needsPassword || password.input.length > 0)
                    onActivated: {
                        root.stateSource.join(root.selected, password.input.text)
                        password.input.clear()
                    }
                }
            }
        }
    }
}

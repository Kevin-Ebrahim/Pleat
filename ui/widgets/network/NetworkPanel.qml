pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Networking
import "../.."
import "WifiScanner.js" as WifiScanner
import "../../components/DeviceList.js" as DeviceList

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
        connect: "Connecting…", disconnect: "Disconnecting…",
        activate: "Connecting…", forget: "Forgetting network…"
    })[stateSource.operation] || (!selected && stateSource.service.connectivity === NetworkConnectivity.Portal
                                  ? "Sign in via browser" : "")
    readonly property var connection: stateSource.canBrowse && stateSource.wireless ? stateSource.current ?? wifi : null
    readonly property string signalLabel: stateSource.current ? stateSource.data.strength + (width < 265 ? "%" : "% signal") : ""
    property bool details: false
    property var profile: null
    property var selected: null
    property bool needsPassword: false
    property real progress: 1
    property bool wholePage: false
    readonly property real slide: (Style.reduced ? 0 : selected || details ? 6 : -6) * (1 - progress)
    NumberAnimation {
        id: navigation
        target: root; property: "progress"; to: 1
        duration: !root.enabled || root.tones.motionEnabled === false ? 0
            : Style.reduced ? Style.feedbackMs : Style.navigationMs
        onDurationChanged: complete()
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
    function navigate(byPointer, whole = false) {
        wholePage = whole
        if (!byPointer || !navigation.duration) {
            navigation.complete()
            return
        }
        if (navigation.running) navigation.stop()
        else progress = 0
        navigation.start()
    }

    implicitHeight: details ? detailView.implicitHeight : content.implicitHeight
    Behavior on implicitHeight {
        enabled: root.visible && root.enabled && !Style.reduced && root.stateSource.spec.popup?.duration !== 0
        NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
    }

    readonly property var scanDevice: enabled && stateSource.canBrowse ? wifi : null
    property var releaseScan: null
    Component.onDestruction: if (releaseScan) releaseScan()

    WifiInfo {
        id: wifiInfo
        device: root.scanDevice
        connection: root.connection
        onScanFailed: root.stateSource.error = "Could not refresh networks"
    }
    Timer { id: joined; interval: 1200 }
    function showDetails(saved = null, byPointer = false) {
        if (stateSource.busy || (!saved && !connection)) return
        if (selected) clearSelection()
        stateSource.error = ""
        profile = saved
        details = true
        navigate(byPointer, true)
        detailView.forceActiveFocus()
    }
    function closeDetails(byPointer = false) {
        const fromSaved = !!profile
        details = false
        profile = null
        navigate(byPointer, true)
        if (fromSaved) picker.focusResults()
        else if (connection && !byPointer) card.forceActiveFocus()
        else root.forceActiveFocus()
    }
    onConnectionChanged: {
        if (details && !profile) closeDetails()
    }
    onScanDeviceChanged: {
        if (releaseScan) releaseScan()
        releaseScan = scanDevice ? WifiScanner.acquire(scanDevice) : null
        if (enabled && !scanDevice && details) closeDetails()
    }
    Keys.onEscapePressed: event => {
        if (details) closeDetails()
        else event.accepted = false
    }

    function select(network, retry = false, byPointer = false) {
        if (stateSource.busy || !nearby.includes(network)) return
        if (!retry) stateSource.error = ""
        selected = network
        navigate(byPointer)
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
    function goBack(byPointer = false) {
        stateSource.error = ""
        clearSelection()
        navigate(byPointer)
        picker.focusResults()
    }
    onNearbyChanged: {
        if (selected && !nearby.includes(selected)) {
            navigation.complete()
            picker.reset()
            clearSelection()
        }
    }
    onEnabledChanged: if (!enabled) password.input.clear()
    Connections {
        target: root.stateSource
        function onWifiJoined() {
            if (root.details) root.closeDetails()
            picker.reset()
            joined.restart()
        }
        function onProfileRemoved(uuid) {
            if (root.profile?.uuid === uuid || (root.details && !root.profile)) root.closeDetails()
            wifiInfo.refreshProfiles()
        }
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

    readonly property Component panelHeader: Component {
        Item {
            Keys.onEscapePressed: event => {
                if (root.details) root.closeDetails()
                else event.accepted = false
            }
            PanelIconButton {
                x: -8
                visible: root.details
                tones: root.tones
                label: "Back to networks"
                icon: "󰅁"
                fallback: "‹"
                size: 22
                onActivated: root.closeDetails(pointerActivation)
            }
            Text {
                x: root.details ? 29 : 0
                width: parent.width - (root.details ? x : 36)
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                text: root.details ? root.profile?.name ?? root.stateSource.current?.name ?? "Wi-Fi" : root.stateSource.title
                textFormat: Text.PlainText
                elide: Text.ElideRight
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                color: root.tones.ink
            }
            PanelIconButton {
                anchors.right: parent.right
                anchors.rightMargin: -10
                visible: !root.details
                tones: root.tones
                label: "Network settings"
                icon: "󰒓"
                fallback: "⚙"
                onActivated: Quickshell.execDetached(["sh", "-c",
                    "if command -v nm-connection-editor >/dev/null; then exec nm-connection-editor; else exec xdg-terminal-exec nmtui; fi"])
            }
        }
    }

    WifiDetails {
        id: detailView
        visible: root.details
        width: parent.width
        opacity: root.progress
        transform: Translate { x: root.slide }
        stateSource: root.stateSource
        info: wifiInfo
        profile: root.profile
        signalLabel: root.signalLabel
        message: root.message
    }

    Column {
        id: content
        visible: !root.details
        opacity: root.wholePage ? root.progress : 1
        transform: Translate { x: root.wholePage ? root.slide : 0 }
        width: parent.width
        spacing: 10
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
        PanelButton {
            id: card
            width: parent.width; height: 66
            radius: 12
            visible: !!root.connection
            tones: root.tones
            label: "Connection details for " + name.text
            labelOpacity: 0
            backgroundColor: Qt.alpha(root.tones.accent, 0.12)
            onActivated: root.showDetails(null, pointerActivation)
            Note {
                id: name
                x: 13; y: 10
                width: strength.x - x - 6
                text: root.stateSource.current?.name || "Wi-Fi"
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
                font.bold: true
                font.pixelSize: 15
                color: root.tones.accent
            }
            Item {
                x: 13; y: 38
                width: strength.x - x - 6
                Note {
                    id: ipAddress
                    width: Math.min(implicitWidth, parent.width)
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                    text: wifiInfo.address || root.wifi?.name || ""
                    font.pixelSize: 12
                }
                Note {
                    width: implicitWidth
                    x: ipAddress.width + 8
                    visible: !!wifiInfo.band && x + width <= parent.width
                    text: "·  " + wifiInfo.band
                    font.pixelSize: 12
                }
            }
            Note {
                id: strength
                anchors.right: parent.right
                anchors.rightMargin: 43
                anchors.verticalCenter: parent.verticalCenter
                width: implicitWidth
                text: root.signalLabel
                font.pixelSize: 12
            }
            Glyph {
                anchors.right: parent.right
                anchors.rightMargin: 13
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                size: 19
                icon: joined.running ? "󰄬" : "󰅂"
                fallback: joined.running ? "✓" : "›"
                tint: joined.running ? root.tones.accent : root.tones.muted
            }
        }
        Note {
            visible: !root.selected && !!root.message
            color: root.tones.accent
            text: root.message
        }
        Item {
            visible: root.stateSource.canBrowse
            width: parent.width; height: 9
            Rectangle {
                y: 4
                width: parent.width; height: 1
                color: root.tones.line
            }
        }
        WifiBrowser {
            id: picker
            width: parent.width
            visible: root.stateSource.canBrowse && !root.selected
            enabled: !root.stateSource.busy
            opacity: root.wholePage ? 1 : root.progress
            transform: Translate { x: root.wholePage ? 0 : root.slide }
            nearby: root.nearby
            stateSource: root.stateSource
            info: wifiInfo
            onChosen: (entry, pointer) => {
                if (entry.uuid) root.showDetails(entry.uuid === wifiInfo.uuid ? null : entry, pointer)
                else root.select(entry, false, pointer)
            }
        }
        Column {
            width: parent.width
            visible: !!root.selected
            opacity: root.progress
            spacing: 9
            Keys.onEscapePressed: root.goBack()
            Note {
                transform: Translate { x: root.slide }
                width: parent.width - 24
                text: root.selected?.name ?? ""
                Spinner {
                    anchors.left: parent.right
                    anchors.leftMargin: 6
                    anchors.verticalCenter: parent.verticalCenter
                    tones: root.tones
                    active: root.stateSource.operation === "connect"
                }
                font.bold: true
                font.pixelSize: 15
                color: root.tones.ink
            }
            Note {
                transform: Translate { x: root.slide }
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
                    onActivated: root.goBack(back.pointerActivation)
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

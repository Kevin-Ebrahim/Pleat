pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Networking

Item {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    readonly property var wifi: stateSource.wifi
    readonly property var wired: stateSource.wired
    readonly property var available: stateSource.canBrowse ? wifi.networks.values.filter(n => n.name && !n.connected) : []
    property var nearby: []
    // Sort on membership changes. Strength updates should only redraw the
    // glyphs, leaving the network under the pointer and keyboard focus alone.
    onAvailableChanged: {
        nearby = available.slice().sort((a, b) => Number(b.known) - Number(a.known)
                                        || b.signalStrength - a.signalStrength)
    }
    property var selected: null
    property bool needsPassword: false
    implicitHeight: content.implicitHeight
    Behavior on implicitHeight {
        enabled: root.visible && root.enabled && !Style.reduced && root.stateSource.spec.popup?.duration !== 0
        NumberAnimation { duration: 165; easing.type: Easing.OutCubic }
    }

    // Release the scanner when this page loses ownership, including during a crossfade.
    Binding {
        id: scanner
        target: root.wifi
        property: "scannerEnabled"
        value: true
        when: root.enabled && root.stateSource.canBrowse
    }

    // A loader may destroy the panel without first disabling it.
    Component.onDestruction: scanner.when = false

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
            visible: !!root.wired && !root.wired.hasLink && !root.stateSource.ethernet && !root.wifi
            text: "Ethernet cable unplugged"
        }
        Rectangle {
            width: parent.width; height: 32
            visible: !!root.wifi
            radius: 9
            activeFocusOnTab: toggle.enabled
            color: activeFocus || toggle.containsMouse ? root.tones.line : "transparent"
            Accessible.role: Accessible.CheckBox
            Accessible.name: "Wi-Fi"
            Accessible.checked: root.stateSource.radio
            Accessible.onPressAction: root.stateSource.toggleWifi()
            Keys.onSpacePressed: root.stateSource.toggleWifi()
            Keys.onReturnPressed: root.stateSource.toggleWifi()
            Glyph {
                x: 4
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                icon: root.stateSource.radio ? "󰤨" : "󰤮"
                fallback: "W"
                tint: root.stateSource.radio ? root.tones.accent : root.tones.muted
            }
            Text {
                x: 34
                anchors.verticalCenter: parent.verticalCenter
                text: "Wi-Fi"
                color: root.tones.ink
                font.family: root.tones.family
                font.pixelSize: 15
            }
            SwitchMark {
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                checked: root.stateSource.radio
                tones: root.tones
                pressed: toggle.pressed
                enabled: root.stateSource.canToggle
            }
            MouseArea {
                id: toggle
                anchors.fill: parent
                hoverEnabled: true
                enabled: root.stateSource.canToggle && !root.stateSource.busy
                cursorShape: Qt.PointingHandCursor
                onClicked: root.stateSource.toggleWifi()
            }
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
            visible: text !== ""
            color: root.tones.accent
            text: root.stateSource.error || ({
                enable: "Turning Wi-Fi on…", disable: "Turning Wi-Fi off…",
                connect: "Connecting…", disconnect: "Disconnecting…"
            })[root.stateSource.operation] || (root.stateSource.service.connectivity === NetworkConnectivity.Portal
                                               ? "Sign in through your browser" : "")
        }
        Rectangle {
            visible: root.stateSource.canBrowse
            width: parent.width; height: 1
            color: root.tones.line
        }
        Note {
            visible: picker.visible
            text: "Available networks"
        }
        SearchList {
            id: picker
            width: parent.width
            visible: root.stateSource.canBrowse && !root.selected
            enabled: !root.stateSource.busy
            entries: root.nearby
            hint: "Search Wi-Fi"
            emptyMessage: root.stateSource.wireless ? "No other networks nearby" : "No networks found"
            tones: root.tones
            onChosen: network => root.select(network)
            delegate: Rectangle {
                id: row
                required property var modelData
                width: ListView.view.width; height: 38
                radius: 9
                color: mouse.containsMouse || activeFocus ? root.tones.line : "transparent"
                Accessible.name: modelData.name
                Accessible.role: Accessible.Button
                Accessible.onPressAction: picker.chosen(modelData)
                Glyph {
                    x: 9
                    anchors.verticalCenter: parent.verticalCenter
                    icon: root.stateSource.wifiIcon(row.modelData.signalStrength)
                    family: root.tones.family
                    fallback: "W"
                    tint: root.tones.muted
                    size: 16
                }
                Text {
                    x: 36
                    width: tag.x - x - 8
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.family: root.tones.family
                    font.pixelSize: 14
                    color: root.tones.ink
                }
                Text {
                    id: tag
                    anchors.right: parent.right
                    anchors.rightMargin: 9
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.stateSource.securityLabel(row.modelData)
                    color: row.modelData.known ? root.tones.accent : root.tones.muted
                    font.family: root.tones.family
                    font.pixelSize: 12
                }
                MouseArea {
                    id: mouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: picker.chosen(row.modelData)
                }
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
                text: !root.selected ? "" : !root.stateSource.supported(root.selected)
                      ? "Set up this network in NetworkManager first."
                      : Math.round(root.selected.signalStrength * 100) + "% signal  ·  "
                        + root.stateSource.securityLabel(root.selected)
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

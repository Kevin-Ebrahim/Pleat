pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Networking
import "../.."

Column {
    id: root
    required property var stateSource
    required property WifiInfo info
    required property var nearby
    readonly property var tones: stateSource.tones
    property bool saved: false
    property bool searching: false
    signal forgetRequested(var profile, bool pointer)
    signal chosen(var entry, bool pointer)
    spacing: 8

    function reset() { search.input.clear() }
    function focusResults() { picker.focusResults() }
    function toggleSearch() {
        searching = !searching
        reset()
        if (searching) search.input.forceActiveFocus()
        else find.forceActiveFocus()
    }

    Item {
        width: parent.width; height: 34
        SegmentedControl {
            id: tabs
            visible: !root.searching
            width: find.x - 5
            tones: root.tones
            TextMetrics {
                id: savedLabel
                font.family: root.tones.family
                font.pixelSize: 13
                text: "Saved (" + root.info.profiles.length + ")"
            }
            labels: ["Nearby", root.info.profilesFailed || width / 2 < savedLabel.advanceWidth + 13
                ? "Saved" : savedLabel.text]
            selectedIndex: Number(root.saved)
            onChosen: value => {
                root.saved = !!value
                root.stateSource.error = ""
                if (value) root.info.refreshProfiles()
            }
        }
        PanelField {
            id: search
            visible: root.searching
            width: tabs.width
            tones: root.tones
            hint: root.saved ? "Search saved" : "Search Wi-Fi"
        }
        PanelIconButton {
            id: find
            x: parent.width - 69; y: 1
            tones: root.tones
            label: root.searching ? "Close search" : "Search Wi-Fi"
            icon: root.searching ? "󰅖" : "󰍉"
            fallback: root.searching ? "×" : "?"
            onActivated: root.toggleSearch()
        }
        PanelIconButton {
            x: parent.width - 32; y: 1
            tones: root.tones
            pending: root.info.scanning
            label: pending ? "Scanning" : "Refresh networks"
            icon: "󰑐"
            fallback: "↻"
            onActivated: {
                root.stateSource.error = ""
                root.info.rescan()
            }
        }
    }
    SearchList {
        id: picker
        width: parent.width
        widget: root.stateSource
        searchField: search
        hint: search.hint
        entries: root.saved ? root.info.profiles : root.nearby
        emptyMessage: root.saved ? (root.info.profilesFailed ? "Could not load saved networks" : "No saved networks")
            : root.stateSource.wireless ? "No other networks nearby" : "No networks found"
        keyFor: entry => entry.uuid ?? entry
        onChosen: (entry, pointer) => root.chosen(entry, pointer)
        delegate: DeviceRow {
            id: row
            searchList: picker
            actionWidth: forget.visible ? forget.width + 3 : 0
            Keys.onDeletePressed: if (forget.visible && forget.enabled) forget.activated(false)
            PanelIconButton {
                id: forget
                anchors.right: parent.right
                anchors.rightMargin: 3
                anchors.verticalCenter: parent.verticalCenter
                visible: !!row.entry.uuid
                enabled: root.info.canForget(row.entry.uuid)
                activeFocusOnTab: false
                hoverEnabled: row.hoverEnabled
                tones: root.tones
                label: "Forget " + row.label
                icon: "󰆴"
                fallback: "×"
                size: 15
                onActivated: byPointer => root.forgetRequested(row.entry, byPointer)
            }
            tones: root.tones
            label: entry.name
            fallback: "W"
            icon: entry.uuid ? "󰃀" : root.stateSource.wifiIcon(entry.signalStrength)
            status: entry.uuid ? (root.info.isActive(entry.uuid) ? "Connected" : "")
                               : root.stateSource.securityLabel(entry)
            statusIcon: entry.uuid || entry.known ? ""
                : entry.security === WifiSecurityType.Open ? "󰿆" : "󰌾"
            highlighted: !!entry.known || root.info.isActive(entry.uuid)
        }
    }
}

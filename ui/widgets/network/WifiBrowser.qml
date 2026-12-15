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
    property real revealProgress: 1
    signal chosen(var entry, bool pointer)
    spacing: 8

    function reset() { search.input.clear() }
    function focusResults() { picker.focusResults() }
    function toggleSearch(pointer) {
        searching = !searching
        reset()
        if (searching) search.input.forceActiveFocus()
        else find.forceActiveFocus()
        if (pointer && tones.motionEnabled) reveal.restart()
        else reveal.complete()
    }
    Keys.onEscapePressed: event => {
        if (searching) toggleSearch(false)
        else event.accepted = false
    }

    Item {
        width: parent.width; height: 34
        SegmentedControl {
            id: tabs
            opacity: root.revealProgress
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
            opacity: root.revealProgress
            visible: root.searching
            width: tabs.width
            tones: root.tones
            hint: root.saved ? "Search saved" : "Search Wi-Fi"
            onMoveDown: picker.focusResults()
            onAccepted: if (picker.results.length === 1) root.chosen(picker.results[0], false)
        }
        NumberAnimation {
            id: reveal
            target: root; property: "revealProgress"
            from: 0; to: 1
            duration: Style.reduced ? Style.feedbackMs : Style.navigationMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
        PanelIconButton {
            id: find
            x: parent.width - 69; y: 1
            tones: root.tones
            label: root.searching ? "Close search" : "Search Wi-Fi"
            icon: root.searching ? "󰅖" : "󰍉"
            fallback: root.searching ? "×" : "?"
            onActivated: root.toggleSearch(pointerActivation)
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
        onChosen: entry => root.chosen(entry, false)
        delegate: DeviceRow {
            hoverEnabled: picker.hoverEnabled
            onPressed: picker.stopScroll()
            tones: root.tones
            label: entry.name
            fallback: "W"
            icon: entry.uuid ? "󰃀" : root.stateSource.wifiIcon(entry.signalStrength)
            status: entry.uuid ? (entry.uuid === root.info.uuid ? "Connected" : "")
                               : root.stateSource.securityLabel(entry)
            locked: !entry.uuid && !entry.known && entry.security !== WifiSecurityType.Open
            highlighted: !!entry.known || entry.uuid === root.info.uuid
            onActivated: root.chosen(entry, pointerActivation)
        }
    }
}

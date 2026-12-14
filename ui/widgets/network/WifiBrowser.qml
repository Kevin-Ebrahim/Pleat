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
    function switchTab(value, pointer) {
        if (value === saved) return
        saved = value
        stateSource.error = ""
        if (saved) info.refreshProfiles()
        slide.stop()
        if (pointer && tones.motionEnabled && !Style.reduced) slide.start()
        else thumb.position = saved ? 1 : 0
    }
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
        Rectangle {
            id: tabs
            opacity: root.revealProgress
            visible: !root.searching
            width: find.x - 5; height: 34
            color: Qt.alpha(root.tones.ink, 0.045)
            radius: 10
            Rectangle {
                id: thumb
                property real position: 0
                x: 3 + position * width; y: 3
                width: (parent.width - 6) / 2; height: 28
                radius: 8
                color: Qt.alpha(root.tones.ink, 0.105)
                NumberAnimation on position {
                    id: slide
                    running: false
                    to: root.saved ? 1 : 0
                    duration: Style.navigationMs
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Style.feedbackEase
                }
            }
            Repeater {
                model: 2
                delegate: PanelButton {
                    required property int index
                    x: 3 + index * width; y: 3
                    width: thumb.width; height: 28
                    tones: root.tones
                    label: index === 0 ? "Nearby" : root.info.profilesFailed || width < 82 ? "Saved"
                        : "Saved (" + root.info.profiles.length + ")"
                    fontSize: width < 85 ? 12 : 13
                    labelOpacity: root.saved === (index === 1) ? 1 : 0.8
                    Accessible.role: Accessible.PageTab
                    Accessible.selected: root.saved === (index === 1)
                    onActivated: root.switchTab(index === 1, pointerActivation)
                }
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
        tones: root.tones
        searchField: search
        hint: search.hint
        entries: root.saved ? root.info.profiles : root.nearby
        emptyMessage: root.saved ? (root.info.profilesFailed ? "Could not load saved networks" : "No saved networks")
            : root.stateSource.wireless ? "No other networks nearby" : "No networks found"
        onChosen: entry => root.chosen(entry, false)
        delegate: DeviceRow {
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

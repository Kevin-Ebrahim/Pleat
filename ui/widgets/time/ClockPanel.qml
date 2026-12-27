pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var source
    required property var clock
    property PopupPage islandPage
    readonly property bool zoneInBar: source.calendar && !!islandPage?.islandHeader && !islandPage.islandHeader.paired
    property Item zoneShortcut
    property bool searching: false
    onClockChanged: if (searching) closeSearch(true)
    readonly property var display: clock ?? source
    readonly property string localZone: Qt.formatDateTime(display.clock.date, "t")
    readonly property var tones: source.tones
    readonly property MonthGrid grid: month.item as MonthGrid
    readonly property date day: grid?.selected ?? display.today
    readonly property bool ready: display.reading.ready
    readonly property string dateText: ready ? Qt.formatDate(day, source.dateFormat) : "—"
    spacing: 12

    // Leave focus on the host for Escape until the grid can accept keys.
    function navigateWhileOpening(key) {
        return !searching && grid?.navigate(key)
    }
    function focusDates() {
        if (enabled && !searching) grid?.focusDates()
    }
    onEnabledChanged: focusDates()
    Connections {
        target: root.source
        function onRefresh() { root.focusDates() }
    }

    function openSearch() {
        searching = true
        picker.searchField.input.forceActiveFocus()
    }
    function closeSearch(byPointer = false) {
        searching = false
        picker.reset()
        if (byPointer) forceActiveFocus()
        else if (source.calendar) zoneShortcut?.forceActiveFocus()
        else zoneButton.forceActiveFocus()
    }
    function handleEscape() {
        if (searching) closeSearch()
        else return false
        return true
    }

    component ZoneButton: PanelIconButton {
        id: shortcut
        visible: !!root.clock && !root.searching
        anchors.verticalCenter: parent.verticalCenter
        tones: root.tones
        label: "Time zone"
        icon: "󰇧"; fallback: "TZ"
        onActivated: root.openSearch()
        Binding { target: root; property: "zoneShortcut"; value: shortcut; when: shortcut.visible }
    }

    readonly property Component islandHeader: zoneInBar ? actions : null
    Component {
        id: actions
        Item {
            ZoneButton {
                anchors.right: parent.right
                Keys.onEscapePressed: root.islandPage.host.dismiss(true)
            }
        }
    }

    component Heading: Text {
        property real availableWidth: width
        readonly property string preferred: !root.ready ? (root.display.reading.unavailable ? "Unavailable" : "—") : root.source.calendar
            ? Qt.formatDate(root.day, root.source.spec.date_format ?? (availableWidth < 220 ? "ddd, d MMM" : "dddd, d MMMM"))
            : root.source.data.time
        text: preferred
        textFormat: Text.PlainText
        font.family: root.tones.family
        font.bold: true
        font.pixelSize: root.source.calendar ? 17 : 27
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 13
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
        color: root.source.calendar ? root.tones.ink : root.tones.accent
    }

    readonly property Component panelHeader: searching ? picker.panelHeader
        : source.calendar ? dateAction : islandPage?.joined ? null : heading
    Component {
        id: heading
        Heading {
            MouseArea {
                width: parent.paintedWidth; height: parent.height
                acceptedButtons: Qt.RightButton
                onClicked: root.clock.trigger()
            }
        }
    }
    Component {
        id: dateAction
        Item {
            CopyButton {
                id: copyDate
                x: -7
                readonly property real available: parent.width - (inlineZone.visible ? inlineZone.width : 0)
                readonly property real iconSpace: 38
                width: Math.min(dateLabel.implicitWidth + iconSpace, available - x)
                height: parent.height
                tones: root.tones
                enabled: root.ready
                subject: "date"
                value: root.dateText
                revealIcon: true
                Accessible.description: value
                TextMetrics {
                    id: minimumDate
                    text: dateLabel.preferred
                    font.family: dateLabel.font.family
                    font.bold: dateLabel.font.bold
                    font.pixelSize: dateLabel.minimumPixelSize
                }
                Heading {
                    id: dateLabel
                    availableWidth: copyDate.available
                    // Measure against the space left after the copy and zone controls.
                    text: root.ready && minimumDate.advanceWidth > availableWidth - copyDate.x - copyDate.iconSpace
                        ? Qt.formatDate(root.day, "d MMM yyyy") : preferred
                    x: 7
                    width: parent.width - copyDate.iconSpace
                    height: parent.height
                }
                PanelHint {
                    tones: root.tones
                    requested: dateLabel.text !== dateLabel.preferred && (copyDate.hovered || copyDate.activeFocus)
                    label: root.dateText
                }
            }
            ZoneButton {
                id: inlineZone
                anchors.right: parent.right
                visible: !root.zoneInBar && !!root.clock
            }
        }
    }

    Text {
        visible: !root.source.calendar && !root.searching
        width: parent.width
        font.family: root.tones.family
        font.pixelSize: root.width < 230 ? 12 : 14
        color: root.tones.ink
        text: root.dateText
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }
    Rectangle { visible: !root.source.calendar && !root.searching; width: parent.width; height: 1; color: root.tones.line }
    PanelButton {
        id: zoneButton
        visible: !root.source.calendar && !root.searching
        tones: root.tones
        width: parent.width; height: 34
        label: "Time zone"
        backgroundColor: Qt.alpha(tones.ink, 0.055)
        labelOpacity: 0
        Accessible.description: zoneName.text
        onActivated: root.openSearch()
        Text {
            id: zoneLabel
            x: 11
            anchors.verticalCenter: parent.verticalCenter
            text: zoneButton.label
            color: root.tones.ink
            font.family: root.tones.family
            font.pixelSize: 13
        }
        Text {
            id: zoneName
            anchors.left: zoneLabel.right
            anchors.leftMargin: 8
            anchors.right: arrow.left
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            text: root.clock?.reading.unavailable ? "Unavailable"
                : root.clock?.zone ? TimeZones.city(root.clock.zone)
                : width < 135 ? "Automatic" : "Automatic · " + root.localZone
            elide: Text.ElideRight
            color: root.tones.accent
            font.family: root.tones.family
            font.pixelSize: 13
        }
        Glyph {
            id: arrow
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            icon: "󰅂"; fallback: "›"
            family: root.tones.family
            tint: root.tones.muted
            size: 15
        }
    }
    TimeZonePicker {
        id: picker
        width: parent.width
        visible: root.searching
        widget: root.source
        clockMode: true
        selection: root.clock?.zone ?? ""
        localZone: root.localZone
        onBack: byPointer => root.closeSearch(byPointer)
        onPicked: (zone, byPointer) => {
            root.clock.setZone(zone)
            root.closeSearch(byPointer)
        }
    }
    Loader {
        id: month
        width: parent.width
        active: root.source.calendar && root.ready
        visible: active && !root.searching
        // A late time-zone lookup can finish after the opening focus request.
        onLoaded: if (root.islandPage?.host.focus) root.focusDates()
        sourceComponent: MonthGrid {
            tones: root.tones
            today: root.display.today
            sunday: root.source.spec.week_start === "sunday"
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Column {
    id: root
    required property var source
    required property var clock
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

    Connections {
        target: root.source
        function onRefresh() {
            if (root.grid && !root.searching) root.grid.focusDates()
        }
    }

    function openSearch() {
        searching = true
        picker.searchField.input.forceActiveFocus()
    }
    function closeSearch(byPointer = false) {
        searching = false
        picker.reset()
        if (byPointer) forceActiveFocus()
        else if (source.calendar) zoneShortcut.forceActiveFocus()
        else zoneButton.forceActiveFocus()
    }
    Keys.onEscapePressed: event => {
        if (searching) closeSearch()
        else event.accepted = false
    }

    readonly property Component panelHeader: searching ? picker.panelHeader : heading
    Component {
        id: heading
        Text {
            text: !root.ready ? (root.display.reading.unavailable ? "Unavailable" : "—") : root.source.calendar
                ? Qt.formatDate(root.day, root.source.spec.date_format ?? (width < 220 ? "ddd, d MMM" : "dddd, d MMMM"))
                : root.source.data.time
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.bold: true
            font.pixelSize: root.source.calendar ? 17 : 27
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 13
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            color: root.source.calendar ? root.tones.ink : root.tones.accent
            MouseArea {
                enabled: !root.source.calendar
                width: parent.paintedWidth; height: parent.height
                acceptedButtons: Qt.RightButton
                onClicked: root.clock.trigger()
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
        sourceComponent: MonthGrid {
            tones: root.tones
            today: root.display.today
            sunday: root.source.spec.week_start === "sunday"
        }
    }
    Rectangle { visible: month.visible; width: parent.width; height: 1; color: root.tones.line }
    Item {
        visible: root.source.calendar && !root.searching
        width: parent.width; height: 34
        PanelButton {
            visible: root.grid?.away ?? false
            label: "Today"
            height: parent.height
            tones: root.tones
            labelColor: tones.accent
            onActivated: root.grid.reset(pointerActivation)
        }
        PanelIconButton {
            id: zoneShortcut
            visible: !!root.clock
            anchors.right: copyDate.left
            anchors.rightMargin: 6
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            label: "Time zone"
            icon: "󰇧"; fallback: "TZ"
            onActivated: root.openSearch()
        }
        PanelButton {
            id: copyDate
            enabled: root.ready
            anchors.right: parent.right
            width: 92; height: parent.height
            tones: root.tones
            backgroundColor: Qt.alpha(tones.ink, 0.065)
            label: feedback.running ? "Copied" : "Copy date"
            labelColor: feedback.running ? tones.accent : tones.ink
            Timer { id: feedback; interval: 1100 }
            onActivated: {
                Quickshell.clipboardText = root.dateText
                feedback.restart()
            }
        }
    }
    onDateTextChanged: feedback.stop()
}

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
    readonly property date day: (month.item as MonthGrid)?.selected ?? display.today
    readonly property string dateText: Qt.formatDate(day, source.dateFormat)
    spacing: 12

    function closeSearch(byPointer = false) {
        searching = false
        picker.reset()
        if (byPointer) forceActiveFocus()
        else zoneButton.forceActiveFocus()
    }
    Keys.onEscapePressed: event => {
        if (searching) closeSearch()
        else event.accepted = false
    }

    readonly property Component panelHeader: searching ? picker.panelHeader : timeHeader
    Component {
        id: timeHeader
        Text {
            text: root.display.data.time
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.bold: true
            font.pixelSize: 27
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 13
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            color: root.tones.accent
            MouseArea {
                enabled: !!root.clock
                width: parent.paintedWidth; height: parent.height
                acceptedButtons: Qt.RightButton
                onClicked: root.clock.trigger()
            }
        }
    }

    Text {
        visible: !root.searching
        width: parent.width
        font.family: root.tones.family
        font.pixelSize: root.width < 230 ? 12 : 14
        color: root.tones.ink
        text: root.dateText
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }
    Rectangle { visible: !root.searching; width: parent.width; height: 1; color: root.tones.line }
    PanelButton {
        id: zoneButton
        visible: !!root.clock && !root.searching
        tones: root.tones
        width: parent.width; height: 34
        label: "Time zone"
        backgroundColor: Qt.alpha(tones.ink, 0.055)
        labelOpacity: 0
        Accessible.description: zoneName.text
        onActivated: {
            root.searching = true
            picker.searchField.input.forceActiveFocus()
        }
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
        active: root.source.calendar
        visible: active && !root.searching
        sourceComponent: MonthGrid {
            tones: root.tones
            today: root.display.today
            sunday: root.source.spec.week_start === "sunday"
        }
    }
    component Copy: PanelButton {
        required property string value
        required property string title
        tones: root.tones
        width: (root.width - 8) / 2; height: 34
        backgroundColor: Qt.alpha(tones.ink, 0.065)
        label: feedback.running ? "Copied" : title
        labelColor: feedback.running ? tones.accent : tones.ink
        Timer { id: feedback; interval: 1100 }
        onActivated: {
            Quickshell.clipboardText = value
            feedback.restart()
        }
    }
    Row {
        visible: root.source.calendar && !root.searching
        spacing: 8
        Copy { title: "Copy time"; value: root.display.data.time }
        Copy { title: "Copy date"; value: root.dateText }
    }
}

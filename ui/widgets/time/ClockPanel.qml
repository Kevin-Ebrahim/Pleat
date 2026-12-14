pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Column {
    id: root
    required property var source
    readonly property var tones: source.tones
    readonly property date day: (month.item as MonthGrid)?.selected ?? source.now
    readonly property string dateText: Qt.formatDate(day, source.dateFormat)
    spacing: 12

    readonly property Component panelHeader: Component {
        Text {
            text: root.source.data.time
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.bold: true
            font.pixelSize: 27
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 13
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            color: root.tones.accent
        }
    }

    Text {
        width: parent.width
        font.family: root.tones.family
        font.pixelSize: root.width < 230 ? 12 : 14
        color: root.tones.ink
        text: root.dateText
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
    }
    Rectangle { width: parent.width; height: 1; color: root.tones.line }
    Loader {
        id: month
        width: parent.width
        active: root.source.calendar
        visible: active
        sourceComponent: MonthGrid {
            tones: root.tones
            today: root.source.now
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
        spacing: 8
        Copy { title: "Copy time"; value: root.source.data.time }
        Copy { title: "Copy date"; value: root.dateText }
    }
}

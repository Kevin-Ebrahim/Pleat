pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    property var tones: Style
    required property CommandState command
    readonly property color accent: tones.accent
    readonly property var settings: command?.slider ?? ({})
    readonly property bool adjustable: !!command?.hasValue
    readonly property real fraction: adjustable ? Math.max(0, Math.min(1,
        (command.adjustmentValue - settings.min) / (settings.max - settings.min))) : 0
    // Choose the layout for the range, so dragging across a digit boundary
    // doesn't move the track out from under the pointer.
    Text {
        id: longest
        visible: false
        width: root.width
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font: reading.font
        readonly property real magnitude: Math.max(Math.abs(root.settings.min), Math.abs(root.settings.max))
        text: [(root.settings.min < 0 ? "-" : "") + magnitude, root.settings.unit].join(" ").trim()
    }
    readonly property bool stacked: caption.implicitWidth + Math.max(reading.implicitWidth, longest.implicitWidth) + 10 > width
    implicitHeight: endpoints.y + Math.max(19, endpoints.height + 3)

    Text {
        id: caption
        width: root.stacked ? parent.width : Math.max(0, parent.width - reading.width - 10)
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: root.tones.family
        font.pixelSize: 14
        color: root.tones.ink
        text: root.settings.label ?? root.settings.field ?? ""
    }
    Text {
        id: reading
        width: Math.min(implicitWidth, parent.width)
        x: root.stacked ? 0 : parent.width - width
        y: root.stacked ? caption.height + 3 : 0
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        font.family: root.tones.family
        font.pixelSize: 14
        font.bold: true
        color: root.accent
        text: root.adjustable ? [root.command.adjustmentValue, root.settings.unit].join(" ").trim() : "—"
    }
    SliderTrack {
        id: track
        width: parent.width; y: Math.max(24, reading.y + Math.max(reading.height, longest.height) + 6)
        enabled: root.adjustable
        tones: root.tones
        label: root.settings.label ?? root.settings.field ?? ""
        colors: root.settings.colors
        fraction: root.fraction
        onSeek: ratio => root.command.setValue(root.settings.min + ratio * (root.settings.max - root.settings.min))
        onScroll: delta => root.command.scroll(delta)
        onNudge: steps => root.command.nudge(steps)
    }
    Row {
        id: endpoints
        spacing: 8
        y: track.y + 40
        width: parent.width
        Repeater {
            model: [root.settings.low_label ?? "", root.settings.high_label ?? ""]
            Text {
                required property string modelData
                required property int index
                width: (track.width - endpoints.spacing) / 2
                horizontalAlignment: index ? Text.AlignRight : Text.AlignLeft
                text: modelData
                textFormat: Text.PlainText
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.muted
                wrapMode: Text.Wrap
            }
        }
    }
}

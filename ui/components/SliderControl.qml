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
    implicitHeight: 83

    Text {
        width: parent.width - reading.width - 10
        elide: Text.ElideRight
        font.family: root.tones.family
        font.pixelSize: 14
        color: root.tones.ink
        text: root.settings.label ?? root.settings.field ?? ""
    }
    Text {
        id: reading
        anchors.right: parent.right
        font.family: root.tones.family
        font.pixelSize: 14
        font.bold: true
        color: root.accent
        text: root.adjustable ? [root.command.adjustmentValue, root.settings.unit].join(" ").trim() : "—"
    }
    SliderTrack {
        id: track
        width: parent.width; y: 24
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
        y: 64
        width: parent.width
        Repeater {
            model: [root.settings.low_label ?? "", root.settings.high_label ?? ""]
            Text {
                required property string modelData
                required property int index
                width: track.width / 2
                horizontalAlignment: index ? Text.AlignRight : Text.AlignLeft
                text: modelData
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.muted
                elide: Text.ElideRight
            }
        }
    }
}

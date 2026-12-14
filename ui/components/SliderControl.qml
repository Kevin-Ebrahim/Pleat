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
    MouseArea {
        id: track
        width: parent.width; height: 36; y: 24
        enabled: root.adjustable
        activeFocusOnTab: true
        hoverEnabled: true
        preventStealing: true
        opacity: enabled ? 1 : 0.4
        cursorShape: Qt.PointingHandCursor
        function seek(position) {
            const slider = root.settings
            const travel = rail.width - handle.width
            const ratio = Math.max(0, Math.min(1, (position - rail.x - handle.width / 2) / travel))
            root.command.setValue(slider.min + ratio * (slider.max - slider.min))
        }
        onPressed: mouse => { forceActiveFocus(); seek(mouse.x) }
        onPositionChanged: mouse => { if (pressed) seek(mouse.x) }
        onWheel: wheel => root.command.scroll(wheel.angleDelta.y)
        Keys.onRightPressed: root.command.nudge(1)
        Keys.onLeftPressed: root.command.nudge(-1)
        Accessible.role: Accessible.Slider
        Accessible.name: root.settings.label ?? root.settings.field ?? ""
        Accessible.onIncreaseAction: root.command.nudge(1)
        Accessible.onDecreaseAction: root.command.nudge(-1)
        FocusRing {
            tones: root.tones
            enabled: !track.pressed && !track.containsMouse
            radius: 10
            color: Qt.alpha(root.accent, 0.05)
        }
        Rectangle {
            id: rail
            anchors.centerIn: parent
            width: parent.width - 16; height: 9; radius: height / 2
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: root.settings.colors?.[0] ?? root.tones.line }
                GradientStop { position: 0.5; color: root.settings.colors?.[1] ?? root.tones.muted }
                GradientStop { position: 1; color: root.settings.colors?.[2] ?? root.accent }
            }
        }
        Rectangle {
            id: handle
            visible: root.adjustable
            x: rail.x + (rail.width - width) * root.fraction
            anchors.verticalCenter: parent.verticalCenter
            width: 18; height: width; radius: width / 2
            border.width: 2; border.color: root.tones.paper
            color: root.tones.ink
            scale: track.pressed ? 1.13 : 1
            Behavior on scale { enabled: !Style.reduced; NumberAnimation { duration: 95 } }
        }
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

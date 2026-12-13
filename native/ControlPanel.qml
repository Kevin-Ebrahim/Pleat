pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property WidgetState widget
    readonly property CommandState command: widget as CommandState
    readonly property var slider: command?.slider
    readonly property color accent: widget?.spec.active_color ?? Style.accent
    implicitHeight: slider ? control.y + control.implicitHeight : 40

    MouseArea {
        id: toggle
        width: parent.width; height: 36
        enabled: !!root.widget?.spec.action
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.widget.trigger()
        Accessible.name: root.widget?.title ?? ""
        Accessible.role: Accessible.CheckBox
        Accessible.checked: !!root.widget?.active
        Accessible.onPressAction: root.widget.trigger()
        Glyph {
            id: glyph
            anchors.verticalCenter: parent.verticalCenter
            x: 2
            choices: root.widget?.iconChoices ?? []
            size: root.widget?.spec.size ?? 18
            fallback: root.widget?.fallback ?? ""
            tint: root.widget?.tint ?? Style.ink
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(33, glyph.x + glyph.width + 8)
            font.family: Style.family
            font.pixelSize: 14
            color: Style.ink
            text: root.widget?.failed ? "Unavailable" : root.widget?.suffix ||
                  (root.widget?.active ? "On" : "Off")
        }
        Rectangle {
            visible: toggle.enabled
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: 42; height: 24; radius: 12
            color: root.widget?.active ? root.accent : Style.muted
            opacity: toggle.pressed ? 0.75 : 1
            Rectangle {
                x: root.widget?.active ? 21 : 3
                y: 3; width: 18; height: 18; radius: 9
                color: Style.paper
                Behavior on x {
                    enabled: !Style.reduced
                    NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
                }
            }
        }
    }
    Rectangle {
        visible: !!root.slider
        width: parent.width; height: 1; y: 50
        color: Style.line
    }
    Loader {
        id: control
        width: parent.width
        active: !!root.slider
        y: 67
        sourceComponent: SliderControl {
            command: root.command
            accent: root.accent
        }
    }
}

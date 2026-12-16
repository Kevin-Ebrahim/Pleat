pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property WidgetState widget
    readonly property CommandState command: widget as CommandState
    readonly property var slider: command?.slider
    readonly property var selection: command?.selection
    readonly property bool readOnlyActivity: !!widget?.spec.activity && !widget.spec.action
    readonly property bool showToggle: !selection || !!widget?.spec.action
    readonly property var tones: widget?.tones ?? Style
    readonly property color accent: tones.accent
    implicitHeight: selection ? choices.y + choices.implicitHeight
                              : slider ? control.y + control.implicitHeight : 40

    MouseArea {
        id: toggle
        visible: root.showToggle
        width: parent.width; height: 36
        enabled: !!root.widget?.spec.action
        activeFocusOnTab: true
        function activate(pointer = false) {
            mark.animate = pointer
            root.widget.trigger()
        }
        Keys.onSpacePressed: activate()
        Keys.onReturnPressed: activate()
        Keys.onEnterPressed: activate()
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: activate(true)
        Accessible.name: root.widget?.title ?? ""
        Accessible.role: Accessible.CheckBox
        Accessible.checked: !!root.widget?.active
        Accessible.onPressAction: activate()
        FocusRing { tones: root.tones }
        Glyph {
            id: glyph
            anchors.verticalCenter: parent.verticalCenter
            x: 4
            choices: root.widget?.iconChoices ?? []
            size: root.widget?.spec.size ?? 18
            fallback: root.widget?.fallback ?? ""
            family: root.tones.family
            tint: root.widget?.active ? root.accent
                  : root.widget?.spec.popup?.color ?? root.widget?.spec.color ?? root.tones.ink
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(33, glyph.x + glyph.width + 8)
            font.family: root.tones.family
            font.pixelSize: 14
            color: root.tones.ink
            width: Math.max(0, (mark.visible ? mark.x - 8 : value.visible ? value.x - 8 : parent.width) - x)
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: root.readOnlyActivity ? root.widget.title : root.widget?.failed ? "Unavailable" : root.widget?.suffix ||
                  (root.widget?.active ? "On" : "Off")
        }
        Text {
            id: value
            visible: root.readOnlyActivity
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width * 0.55)
            elide: Text.ElideRight
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.pixelSize: 14
            color: root.tones.muted
            text: root.widget?.failed ? "Unavailable" : root.widget?.activityText || (root.widget?.active ? "On" : "Off")
        }
        SwitchMark {
            id: mark
            visible: toggle.enabled
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            checked: !!root.widget?.active
            pressed: toggle.pressed
        }
    }
    Rectangle {
        width: parent.width; height: 1; y: 50
        visible: root.showToggle && (!!root.slider || !!root.selection)
        color: root.tones.line
    }
    Loader {
        id: control
        width: parent.width
        active: !!root.slider
        y: root.showToggle ? 67 : 0
        sourceComponent: SliderControl {
            command: root.command
            tones: root.tones
        }
    }
    Loader {
        id: choices
        width: parent.width
        active: !!root.selection
        y: root.slider ? control.y + control.implicitHeight + 16 : control.y
        sourceComponent: ChoiceList {
            title: root.selection?.label ?? root.selection?.field ?? ""
            options: root.command?.options ?? []
            current: root.command?.selected ?? null
            tones: root.tones
            enabled: current !== null
            busy: !!root.command?.requested || !!root.command?.writing || !!root.command?.pending
            message: !enabled ? "Unavailable" : root.command?.selectionError ? "Change failed"
                               : root.command?.requested ? "Applying…" : ""
            onChosen: value => root.command.choose(value)
        }
    }
}

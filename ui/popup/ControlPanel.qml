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
                              : slider ? control.y + control.implicitHeight : toggle.height + 4

    MouseArea {
        id: toggle
        visible: root.showToggle
        readonly property bool stacked: root.readOnlyActivity && name.x + name.implicitWidth + 12 + value.implicitWidth > width
        width: parent.width
        height: stacked ? Math.max(36, name.height + 5 + value.height) : 36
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
        Accessible.role: root.readOnlyActivity ? Accessible.StaticText : Accessible.CheckBox
        Accessible.description: root.readOnlyActivity ? value.text : ""
        Accessible.checked: !!root.widget?.active
        Accessible.onPressAction: activate()
        FocusRing { tones: root.tones }
        Glyph {
            id: glyph
            y: name.y + (name.height / Math.max(1, name.lineCount) - height) / 2
            x: Style.rowInset
            choices: root.widget?.iconChoices ?? []
            size: root.widget?.spec.size ?? 18
            fallback: root.widget?.fallback ?? ""
            family: root.tones.family
            tint: root.widget?.active ? root.accent
                  : root.widget?.spec.popup?.color ?? root.widget?.spec.color ?? root.tones.ink
        }
        Text {
            id: name
            y: toggle.stacked ? 0 : (parent.height - height) / 2
            x: Math.max(Style.rowLabelX, glyph.x + glyph.width + 8)
            font.family: root.tones.family
            font.pixelSize: 14
            color: root.tones.ink
            width: Math.max(0, (mark.visible ? mark.x - 8 : value.visible && !toggle.stacked ? value.x - 8 : parent.width) - x)
            wrapMode: toggle.stacked ? Text.Wrap : Text.NoWrap
            elide: toggle.stacked ? Text.ElideNone : Text.ElideRight
            textFormat: Text.PlainText
            text: root.readOnlyActivity ? root.widget.title : root.widget?.failed ? "Unavailable" : root.widget?.suffix ||
                  (root.widget?.active ? "On" : "Off")
        }
        Text {
            id: value
            visible: root.readOnlyActivity
            anchors.right: parent.right
            y: toggle.stacked ? name.height + 5 : (parent.height - height) / 2
            width: toggle.stacked ? name.width : implicitWidth
            wrapMode: Text.Wrap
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
            anchors.rightMargin: Style.switchInset
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            checked: !!root.widget?.active
            pressed: toggle.pressed
        }
    }
    Rectangle {
        width: parent.width; height: 1; y: toggle.height + 14
        visible: root.showToggle && (!!root.slider || !!root.selection)
        color: root.tones.line
    }
    Loader {
        id: control
        width: parent.width
        active: !!root.slider
        y: root.showToggle ? toggle.height + 31 : 0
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

pragma ComponentBehavior: Bound
import QtQuick
import ".."

// A controlled single selection. Only the provider can confirm the new value.
Column {
    id: root
    property var tones: Style
    required property var options
    required property var current
    property var labelFor: option => option.label
    property var detailFor: option => ""
    property string title: ""
    property string message: ""
    property bool busy: false
    property bool byPointer: false
    property color accent: root.tones.accent
    signal chosen(var value)
    spacing: 3

    function focusCurrent(value = current) {
        if (!visible || !enabled) return
        const index = options.findIndex(option => option.value === value)
        if (index >= 0) rows.itemAt(index)?.forceActiveFocus()
        else if (value !== current) focusCurrent()
    }

    Item {
        visible: root.title !== "" || root.message !== ""
        width: parent.width; height: 24
        Text {
            id: heading
            width: Math.max(0, parent.width - (status.text ? status.width + 6 : 0))
            text: root.title
            maximumLineCount: 1
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.tones.muted
            HoverHandler { id: titleHover }
            PanelHint {
                tones: root.tones
                label: root.title
                requested: heading.truncated && titleHover.hovered
            }
        }
        Text {
            id: status
            anchors.right: parent.right
            text: root.message
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.tones.muted
        }
    }
    ListHover { id: hover }
    Repeater {
        id: rows
        model: root.options
        // Discovery can rebuild the rows while the user is navigating them.
        onItemRemoved: (index, item) => {
            if (item.activeFocus) Qt.callLater(root.focusCurrent, (item as ChoiceRow).modelData.value)
        }
        delegate: ChoiceRow {}
        component ChoiceRow: Item {
            id: row
            required property var modelData
            required property int index
            readonly property string label: root.labelFor(modelData)
            readonly property bool selected: root.current === modelData.value
            readonly property bool pointed: pointer.containsMouse && hover.hoverEnabled
            readonly property bool highlighted: pointed || (activeFocus && hover.keyboardNavigation)
            width: root.width; height: 34
            onActiveFocusChanged: if (activeFocus) hover.keyboardNavigation = true
            activeFocusOnTab: enabled
            Accessible.role: Accessible.RadioButton
            Accessible.name: label
            Accessible.description: detail.text
            Accessible.checked: selected
            Accessible.checkable: true
            Accessible.focusable: true
            Accessible.onPressAction: choose()
            Keys.onUpPressed: rows.itemAt((index + rows.count - 1) % rows.count).forceActiveFocus()
            Keys.onDownPressed: rows.itemAt((index + 1) % rows.count).forceActiveFocus()
            Keys.onReturnPressed: choose()
            Keys.onEnterPressed: choose()
            Keys.onSpacePressed: choose()
            function choose(mouse = false) {
                if (!enabled || root.busy) return
                root.byPointer = mouse
                root.chosen(modelData.value)
            }

            PressFace {
                id: face
                anchors.fill: parent
                radius: 9
                down: pointer.pressed && pointer.containsMouse && !root.busy
                motionEnabled: root.tones.motionEnabled
                color: fill.value
                ColorFade {
                    id: fill
                    motionEnabled: root.tones.motionEnabled && hover.hoverEnabled && !row.activeFocus
                    target: row.selected ? Qt.alpha(root.accent, row.highlighted ? 0.28 : 0.14)
                          : row.highlighted ? root.tones.line : "transparent"
                }
                ControlSlide {
                    id: selection
                    destination: row.selected ? 1 : 0
                    motionEnabled: root.tones.motionEnabled
                    shouldAnimate: () => root.byPointer
                }
                Glyph {
                    id: glyph
                    visible: !!icon
                    x: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    family: root.tones.family
                    icon: row.modelData.icon ?? ""
                    fallback: row.modelData.fallback ?? ""
                    size: 16
                    tint: row.selected ? root.accent : root.tones.muted
                }
                Text {
                    id: name
                    x: glyph.visible ? Style.rowLabelX : Style.rowInset
                    width: Math.max(0, detail.x - x - (detail.text ? 8 : 0))
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: root.tones.family
                    font.pixelSize: 14
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    text: row.label
                    maximumLineCount: 1
                    color: row.selected ? root.accent : root.tones.ink
                }
                Text {
                    id: detail
                    text: root.detailFor(row.modelData)
                    maximumLineCount: 1
                    width: Math.min(implicitWidth, parent.width * 0.45)
                    elide: Text.ElideRight
                    textFormat: Text.PlainText
                    font.family: root.tones.family
                    font.pixelSize: 12
                    color: root.tones.muted
                    x: mark.x - Style.rowInset - width
                    anchors.verticalCenter: parent.verticalCenter
                }
                Rectangle {
                    id: mark
                    anchors.right: parent.right
                    anchors.rightMargin: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    width: 13; height: width; radius: width / 2
                    color: "transparent"
                    border.color: row.selected ? root.accent : root.tones.muted
                    Rectangle {
                        anchors.centerIn: parent
                        width: 7; height: width; radius: width / 2
                        color: root.accent
                        opacity: selection.value
                    }
                }
            }
            FocusRing {
                tones: root.tones
                radius: face.radius
                border.color: root.accent
            }
            PanelHint {
                tones: root.tones
                label: detail.truncated ? row.label + "\n" + detail.text : row.label
                requested: (name.truncated || detail.truncated) && row.highlighted && !pointer.pressed
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                anchors.topMargin: row.index === 0 ? 0 : -root.spacing / 2
                anchors.bottomMargin: row.index === rows.count - 1 ? 0 : -root.spacing / 2
                hoverEnabled: true
                cursorShape: root.busy ? Qt.BusyCursor : Qt.PointingHandCursor
                onPressed: hover.keyboardNavigation = false
                onClicked: row.choose(true)
            }
        }
    }
}

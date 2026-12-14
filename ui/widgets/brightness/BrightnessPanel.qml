pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var stateSource
    readonly property var tones: stateSource.tones
    readonly property var display: stateSource.display
    property bool settings: false
    spacing: 12
    Component.onCompleted: stateSource.expanded = true
    Component.onDestruction: if (stateSource) stateSource.expanded = false
    Connections {
        target: root.display
        function onAvailableChanged() { root.settings = false }
    }

    function showSettings(value) {
        settings = value
        forceActiveFocus()
    }
    function escapePage(event) {
        if (settings) showSettings(false)
        else event.accepted = false
    }
    Keys.onEscapePressed: event => escapePage(event)
    readonly property Component panelHeader: Component {
        Item {
            Keys.onEscapePressed: event => root.escapePage(event)
            PanelIconButton {
                visible: root.settings
                x: -8
                tones: root.tones
                label: "Back"
                icon: "󰅁"
                fallback: "‹"
                size: 22
                onActivated: root.showSettings(false)
            }
            Text {
                x: root.settings ? 29 : 0
                width: (undo.visible ? undo.x : gear.visible ? gear.x : parent.width) - x
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                color: root.tones.ink
                text: root.settings ? "Automation" : root.stateSource.title
            }
            PanelButton {
                id: undo
                anchors.right: gear.visible ? gear.left : parent.right
                anchors.rightMargin: 3
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width < 205 ? 30 : 65
                height: 28
                enabled: !root.settings && root.stateSource.canUndo
                visible: opacity > 0
                opacity: enabled ? 1 : 0
                Behavior on opacity {
                    enabled: root.tones.motionEnabled && !root.settings
                    NumberAnimation { duration: Style.feedbackMs }
                }
                tones: root.tones
                label: "Undo"
                labelOpacity: 0
                backgroundColor: Qt.alpha(tones.ink, 0.07)
                Glyph {
                    x: 7; anchors.verticalCenter: parent.verticalCenter
                    family: root.tones.family
                    icon: "󰕌"; fallback: "↶"; size: 16
                    tint: root.tones.ink
                }
                Text {
                    x: 29; anchors.verticalCenter: parent.verticalCenter
                    visible: undo.width > 40
                    font.family: root.tones.family
                    font.pixelSize: 12
                    color: root.tones.ink
                    text: undo.label
                }
                onActivated: root.stateSource.undo()
            }
            PanelIconButton {
                id: gear
                anchors.right: parent.right; anchors.rightMargin: -10
                visible: !root.settings && root.display.available
                tones: root.tones
                label: "Brightness automation"
                icon: "󰒓"; fallback: "⚙"
                onActivated: root.showSettings(true)
            }
        }
    }

    component Channel: Column {
        id: row
        required property Backlight light
        readonly property bool stepped: light.keyboard && light.maximum <= 4
        readonly property string title: light.keyboard ? "Keyboard" : "Display"
        readonly property string error: root.stateSource.readFailed ? "Unavailable" : light.failed ? "Set failed" : ""
        property real remainder: 0
        width: root.width
        visible: light.available && !root.settings
        enabled: !root.stateSource.readFailed
        spacing: stepped ? 6 : 0

        Item {
            width: parent.width; height: 30
            Glyph {
                visible: !row.light.keyboard
                anchors.verticalCenter: parent.verticalCenter
                icon: root.stateSource.symbol
                fallback: "D"
                family: root.tones.family
                tint: root.tones.ink
            }
            PanelIconButton {
                x: -7; anchors.verticalCenter: parent.verticalCenter
                visible: row.light.keyboard
                tones: root.tones
                icon: "󰌌"; fallback: "K"
                label: !row.light.keyboard ? "" : row.light.value ? "Turn keyboard light off" : "Restore keyboard light"
                onActivated: row.light.toggle()
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 27; width: parent.width - x - (reading.visible ? reading.width : editor.visible ? editor.width : 0)
                color: root.tones.ink
                font.family: root.tones.family
                font.pixelSize: 14
                elide: Text.ElideRight
                text: row.title
            }
            PanelButton {
                id: reading
                visible: !editor.visible && (!row.stepped || !!row.error)
                anchors.right: parent.right
                height: 30
                width: row.error ? valueLabel.implicitWidth + 8 : 54
                tones: root.tones
                label: "Edit " + row.title + " brightness"
                enabled: !row.stepped
                Accessible.description: valueLabel.text
                labelOpacity: 0
                Text {
                    id: valueLabel
                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                    font.family: root.tones.family
                    font.pixelSize: 14
                    font.bold: true
                    color: row.error ? Style.config.theme.palette.red : root.tones.accent
                    text: row.error || row.light.percent + "%"
                }
                onActivated: {
                    editor.visible = true
                    editor.input.text = String(row.light.percent)
                    editor.input.forceActiveFocus()
                    editor.input.selectAll()
                }
            }
            PanelField {
                id: editor
                visible: false
                anchors.right: parent.right
                width: 62; height: 30
                tones: root.tones
                hint: "%"
                input.maximumLength: 3
                input.validator: IntValidator { bottom: row.light.keyboard ? 0 : 1; top: 100 }
                input.onActiveFocusChanged: if (!input.activeFocus) visible = false
                Keys.onEscapePressed: {
                    visible = false
                    reading.forceActiveFocus()
                }
                onAccepted: {
                    if (!input.acceptableInput) return
                    row.light.setLevel(Number(input.text) * row.light.maximum / 100)
                    visible = false
                    reading.forceActiveFocus()
                }
            }
        }
        SliderTrack {
            id: slider
            property var gesture: null
            visible: !row.stepped
            width: parent.width
            tones: root.tones
            label: row.title
            filled: true
            fineControl: true
            animateSeek: scaleBar.animate
            fraction: row.light.available ? row.light.value / row.light.maximum : 0
            onDragStarted: gesture = ({})
            onSeek: ratio => row.light.setLevel(ratio * row.light.maximum, gesture)
            onScroll: delta => {
                row.remainder += delta / 120
                const steps = Math.trunc(row.remainder)
                row.remainder -= steps
                if (steps) row.light.nudge(steps, fine)
            }
            onNudge: steps => row.light.nudge(steps, fine)
        }
        Item {
            id: scaleBar
            property bool animate: false
            readonly property bool coarse: row.light.maximum <= 5
            visible: !row.light.keyboard
            width: parent.width; height: 33
            Repeater {
                model: row.light.keyboard ? 0 : Math.min(row.light.maximum, 5)
                delegate: PanelButton {
                    id: preset
                    required property int index
                    readonly property real ratio: scaleBar.coarse ? (index + 1) / row.light.maximum : index / 4
                    readonly property int level: row.light.clamp(ratio * row.light.maximum)
                    readonly property real tick: slider.thumbSize / 2 + (slider.width - slider.thumbSize) * ratio
                    readonly property real interval: (slider.width - slider.thumbSize) / (scaleBar.coarse ? row.light.maximum : 4)
                    readonly property bool endpoint: ratio === 0 || ratio === 1
                    width: endpoint ? Math.min(36, interval / 2 + slider.thumbSize / 2) : Math.min(48, interval)
                    height: 29
                    x: ratio === 0 ? 0 : ratio === 1 ? slider.width - width : tick - width / 2
                    label: !scaleBar.coarse && index === 0 ? "Min" : !scaleBar.coarse && index === 4 ? "Max"
                        : Math.round(ratio * 100) + "%"
                    tones: root.tones
                    primary: level === row.light.value
                    labelOpacity: 0
                    Text {
                        x: Math.max(1, Math.min(preset.tick - preset.x - width / 2, preset.width - width - 1))
                        anchors.verticalCenter: parent.verticalCenter
                        text: preset.label
                        font.family: root.tones.family
                        font.pixelSize: preset.width < 32 && text.length > 3 ? 11 : 12
                        color: preset.primary ? root.tones.accent : root.tones.muted
                    }
                    color: hovered || activeFocus ? tones.line : "transparent"
                    Behavior on color {
                        enabled: root.tones.motionEnabled && !preset.activeFocus
                        ColorAnimation { duration: Style.feedbackMs }
                    }
                    border.color: tones.accent
                    Accessible.name: "Display " + label
                    Rectangle {
                        x: preset.tick - preset.x - 1; y: -5
                        width: 2; height: 4; radius: 1
                        color: preset.primary ? root.tones.accent : Qt.alpha(root.tones.ink, 0.23)
                    }
                    onActivated: {
                        scaleBar.animate = pointerActivation
                        row.light.setLevel(level)
                        scaleBar.animate = false
                    }
                }
            }
        }
        SegmentedControl {
            visible: row.stepped
            width: parent.width
            tones: root.tones
            labels: !row.stepped ? [] : row.light.maximum === 1 ? ["Off", "On"] : row.light.maximum === 2 ? ["Off", "Low", "High"]
                : row.light.maximum === 3 ? ["Off", "Low", "Mid", "High"] : ["Off", "1", "2", "3", "4"]
            selectedIndex: row.stepped ? row.light.value : 0
            accented: true
            onChosen: index => row.light.setLevel(index)
        }
    }
    Channel { light: root.display }
    Rectangle {
        visible: !root.settings && root.display.available && root.stateSource.keyboard.available
        width: root.width; height: 1
        color: root.tones.line
    }
    Channel { light: root.stateSource.keyboard }
    BrightnessSettings {
        width: root.width
        visible: root.settings
        stateSource: root.stateSource
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "../../components/Scroll.js" as Scroll

Column {
    id: root
    property bool presented: false
    required property var stateSource
    readonly property var tones: stateSource.tones
    readonly property var display: stateSource.display
    property bool settings: false
    spacing: 12
    Binding {
        target: root.stateSource
        property: "expanded"
        value: root.presented
    }
    Connections {
        target: root.display
        function onAvailableChanged() { root.settings = false }
    }

    PanelFocus { id: navigation; panel: root }
    function closeSettings(byPointer = false) {
        settings = false
        navigation.restore(byPointer)
    }
    function handleEscape() {
        if (!settings) return false
        closeSettings()
        return true
    }
    readonly property Component panelHeader: Component {
        Item {
            PanelBackButton {
                id: backButton
                visible: root.settings
                tones: root.tones
                onActivated: byPointer => root.closeSettings(byPointer)
            }
            PanelTitle {
                tones: root.tones
                x: root.settings ? backButton.titleX : 0
                width: (gear.visible ? gear.x : parent.width) - x
                text: root.settings ? "Automation" : root.stateSource.title
            }
            PanelIconButton {
                id: gear
                anchors.right: parent.right; anchors.rightMargin: -10
                visible: !root.settings && root.display.available
                tones: root.tones
                label: "Brightness automation"
                icon: "󰒓"; fallback: "⚙"
                onActivated: byPointer => {
                    root.settings = true
                    navigation.enter(gear, byPointer ? null : backButton)
                }
            }
        }
    }

    component Channel: Column {
        id: row
        required property Backlight light
        readonly property var tones: Style.panelColors(root.stateSource.spec, light.keyboard ? Style.cool : Style.warm)
        readonly property color readingColor: Style.readable(tones.accent, tones)
        readonly property bool stepped: light.keyboard && light.available && light.maximum <= 4
        readonly property string title: light.keyboard ? "Keyboard" : "Display"
        readonly property string error: root.stateSource.readFailed ? "Unavailable" : light.failed ? "Set failed" : ""
        width: root.width
        visible: light.available && !root.settings
        enabled: !root.stateSource.readFailed
        spacing: stepped ? 6 : 0

        Item {
            width: parent.width; height: 30
            Item {
                visible: !row.light.keyboard
                anchors.verticalCenter: parent.verticalCenter
                width: 18; height: 18
                Rectangle {
                    anchors.centerIn: parent
                    width: 8; height: 8; radius: 4
                    color: row.tones.accent
                }
                Repeater {
                    model: row.light.keyboard ? 0 : 8
                    delegate: Item {
                        required property int index
                        anchors.fill: parent
                        rotation: index * 45
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.verticalCenter
                            anchors.bottomMargin: 5.5
                            width: 1.5; height: 1.5 + 2 * slider.fraction; radius: 0.75
                            color: row.tones.accent
                        }
                    }
                }
            }
            PanelIconButton {
                x: -7; anchors.verticalCenter: parent.verticalCenter
                visible: row.light.keyboard
                tones: row.tones
                icon: "󰌌"; fallback: "K"
                accented: row.light.value > 0
                label: !row.light.keyboard ? "" : row.light.value ? "Turn keyboard light off" : "Restore keyboard light"
                onActivated: row.light.toggle()
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                x: 27; width: parent.width - x - (reading.visible ? reading.width : 0)
                color: row.tones.ink
                font.family: row.tones.family
                font.pixelSize: 14
                elide: Text.ElideRight
                text: row.title
            }
            BrightnessValue {
                id: reading
                anchors.right: parent.right
                visible: !row.stepped || !!row.error
                enabled: !row.stepped
                tones: row.tones
                tint: row.readingColor
                title: row.title
                percent: row.light.percent
                error: row.error
                allowOff: row.light.keyboard
                onSubmitted: value => row.light.setLevel(value * row.light.maximum / 100)
            }
        }
        SliderTrack {
            id: slider
            visible: !row.stepped
            width: parent.width
            tones: row.tones
            label: row.title
            filled: true
            fineControl: true
            animateSeek: scaleBar.animate
            fraction: row.light.available ? row.light.value / row.light.maximum : 0
            onSeek: ratio => row.light.setLevel(ratio * row.light.maximum)
            property int wheelRemainder: 0
            onScroll: delta => {
                const steps = Scroll.steps(slider, delta)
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
                    width: Math.min(40, slider.width / (scaleBar.coarse ? row.light.maximum + 1 : 5))
                    height: 29
                    x: (slider.width - width) * ratio
                    label: !scaleBar.coarse && index === 0 ? "Min" : !scaleBar.coarse && index === 4 ? "Max"
                        : Math.round(ratio * 100) + "%"
                    tones: row.tones
                    Accessible.selected: level === row.light.value
                    fontSize: width < 32 && label.length > 3 ? 11 : 12
                    labelColor: Accessible.selected ? row.readingColor : tones.muted
                    Accessible.name: "Display " + label
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: -5
                        width: 2; height: 4; radius: 1
                        color: preset.Accessible.selected ? row.tones.accent : Qt.alpha(row.tones.ink, 0.23)
                    }
                    onActivated: byPointer => {
                        scaleBar.animate = byPointer
                        row.light.setLevel(level)
                        scaleBar.animate = false
                    }
                }
            }
        }
        SegmentedControl {
            visible: row.stepped
            width: parent.width
            tones: row.tones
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

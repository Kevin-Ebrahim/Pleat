pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var stateSource
    readonly property var automation: stateSource.automation
    readonly property var display: stateSource.display
    readonly property var prefs: automation.prefs
    readonly property var tones: stateSource.tones
    spacing: 10

    component Note: Text {
        width: root.width
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: 12
        wrapMode: Text.Wrap
    }
    RadioToggle {
        width: parent.width
        tones: root.tones
        icon: "󰚥"; fallback: "AC"
        label: width < 235 ? "Remember levels" : "Remember brightness"
        enabled: !!root.automation.power
        checked: root.prefs.remember
        busy: false
        onToggled: root.prefs.remember = !checked
    }
    Note {
        text: root.automation.power ? "Keep separate levels for battery and AC power." : "No laptop battery detected."
    }
    Item {
        id: profiles
        visible: root.prefs.remember && !!root.automation.power
        enabled: root.automation.source === root.automation.power && !root.stateSource.readFailed
        width: parent.width; height: 30
        Repeater {
            model: ["battery", "ac"]
            delegate: Row {
                id: profile
                required property string modelData
                readonly property bool current: root.automation.power === modelData
                readonly property int level: root.prefs[modelData]
                x: modelData === "ac" ? profiles.width - width : 0
                spacing: profiles.width < 215 ? 5 : 9
                Note {
                    id: name
                    width: implicitWidth
                    anchors.verticalCenter: parent.verticalCenter
                    color: profile.current ? root.tones.accent : root.tones.muted
                    text: profile.modelData === "ac" ? "AC" : "Battery"
                }
                BrightnessValue {
                    compact: true
                    tones: root.tones
                    title: name.text
                    tint: profile.current ? root.tones.accent : root.tones.ink
                    percent: profile.level < 0 || !root.display.available ? -1
                        : Math.round(profile.level / root.display.maximum * 100)
                    initialPercent: percent < 0 ? root.display.percent : percent
                    onSubmitted: value => root.automation.setPercent(profile.modelData, value)
                }
            }
        }
    }
    Note {
        visible: profiles.visible && (root.stateSource.readFailed || root.display.failed)
        color: Style.config.theme.palette.red
        text: root.stateSource.readFailed ? "Brightness unavailable" : "Could not change brightness"
    }
    Rectangle { width: parent.width; height: 1; color: root.tones.line }
    Note {
        text: "Dim when idle"
        font.pixelSize: 14
        color: root.tones.ink
    }
    SegmentedControl {
        readonly property var minutes: [0, 1, 2, 5, 10]
        width: parent.width
        tones: root.tones
        Accessible.name: "Dim when idle"
        labels: minutes.map(value => value ? value + (width < 270 ? "m" : " min") : "Off")
        selectedIndex: Math.max(0, minutes.indexOf(root.prefs.idleMinutes))
        accented: true
        onChosen: index => root.prefs.idleMinutes = minutes[index]
    }
    Note { text: "Lower the display to 10% while idle. Resume at the previous level." }
}

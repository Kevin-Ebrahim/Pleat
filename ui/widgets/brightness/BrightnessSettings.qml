pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var stateSource
    readonly property var automation: stateSource.automation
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
    Row {
        visible: root.prefs.remember && !!root.automation.power
        width: parent.width
        Repeater {
            model: ["battery", "ac"]
            delegate: Note {
                required property string modelData
                readonly property int level: root.prefs[modelData]
                width: root.width / 2
                color: root.automation.power === modelData ? root.tones.accent : root.tones.muted
                text: (modelData === "ac" ? "AC  " : "Battery  ") + (level < 0 ? "—"
                    : Math.round(level / root.stateSource.display.maximum * 100) + "%")
            }
        }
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

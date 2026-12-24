pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Row {
    id: root
    required property var counter
    required property string secondaryLabel
    signal secondaryActivated()

    spacing: 8
    PanelButton {
        width: (root.width - root.spacing) / 2; height: 36
        tones: root.counter.tones
        label: root.secondaryLabel
        secondary: true
        enabled: root.counter.active
        onActivated: root.secondaryActivated()
    }
    PanelButton {
        width: (root.width - root.spacing) / 2; height: 36
        tones: root.counter.tones
        label: root.counter.running ? "Pause" : root.counter.active ? "Resume" : "Start"
        primary: true
        onActivated: root.counter.toggle()
    }
}

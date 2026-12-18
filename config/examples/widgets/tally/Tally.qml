pragma ComponentBehavior: Bound
import QtQuick
import qs

QtObject {
    id: tally
    required property var widget
    property int count: 0
    readonly property int increment: widget.spec.settings.increment
    readonly property string unit: widget.spec.settings.unit
    readonly property bool active: true
    readonly property string text: String(count)

    function trigger() { count += increment }

    readonly property Component indicator: Component {
        Row {
            spacing: 2
            Repeater {
                model: 5
                Rectangle {
                    required property int index
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2; height: 12; radius: 1
                    color: tally.widget.tones.accent
                    opacity: index < (tally.count ? (tally.count - 1) % 5 + 1 : 0) ? 1 : 0.35
                }
            }
        }
    }

    readonly property Component panel: Component {
        Item {
            implicitHeight: 40
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, actions.x - 8)
                elide: Text.ElideRight
                text: tally.count + " " + tally.unit + (tally.count === 1 ? "" : "s")
                color: tally.widget.tones.ink
                font.family: tally.widget.tones.family
                font.pixelSize: 18
                font.bold: true
            }
            Row {
                id: actions
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                PanelButton {
                    tones: tally.widget.tones
                    label: "Reset"
                    enabled: tally.count > 0
                    onActivated: tally.count = 0
                }
                PanelButton {
                    tones: tally.widget.tones
                    label: tally.increment === 1 ? "Add" : "Add " + tally.increment
                    primary: true
                    onActivated: tally.trigger()
                }
            }
        }
    }
}

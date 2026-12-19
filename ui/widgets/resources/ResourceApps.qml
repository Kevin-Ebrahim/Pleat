pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."

Column {
    id: root
    required property ResourceState source
    readonly property var tones: source.tones
    readonly property string metric: source.metric
    readonly property bool ram: metric === "ram"
    property bool expanded: false
    property var rows: null
    spacing: 11

    // Keep names private to the open view and drop the previous counter baseline
    // when switching between processor time, resident memory and graphics.
    Instantiator {
        model: [root.metric]
        delegate: Process {
            id: reader
            required property string modelData
            command: [ResourceFeed.executable, "resource-feed", "--apps", modelData]
            running: true
            Component.onCompleted: root.rows = null
            stdout: SplitParser {
                onRead: data => {
                    if (reader.modelData === root.metric && data.trim()) root.rows = JSON.parse(data)
                }
            }
        }
    }
    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    Label {
        width: root.width
        text: root.ram ? "Resident memory by app" : root.metric === "gpu" ? "GPU engine time by app" : "CPU usage by app"
    }
    Label {
        width: root.width
        visible: !root.rows?.length
        wrapMode: Text.Wrap
        text: !root.rows ? "Measuring…" : root.metric === "gpu" ? "No GPU activity reported by apps." : "No active apps reported."
    }
    Repeater {
        model: Math.min(root.expanded ? 10 : 3, root.rows?.length ?? 0)
        delegate: Column {
            id: row
            required property int index
            readonly property var entry: root.rows?.[index]
            readonly property real amount: entry?.value ?? 0
            width: root.width
            spacing: 5
            Item {
                width: parent.width; height: 18
                Label { text: row.entry?.name ?? ""; color: root.tones.ink; width: value.x - 6 }
                Label {
                    id: value
                    anchors.right: parent.right
                    text: root.ram ? (row.amount / 1024).toFixed(0) + " MiB" : row.amount.toFixed(1) + "%"
                }
            }
            Rectangle {
                width: parent.width
                height: 4; radius: 2
                color: root.tones.line
                Rectangle {
                    color: root.source.colors[root.metric]
                    width: parent.width * Math.min(1, row.amount / (root.ram ? root.source.reading.total || 1 : 100))
                    height: 4; radius: 2
                }
            }
        }
    }
    PanelButton {
        visible: root.rows?.length > 3
        width: parent.width
        tones: root.tones
        label: root.expanded ? "Show fewer" : "Show top " + (root.rows?.length ?? 0)
        onActivated: root.expanded = !root.expanded
    }
}

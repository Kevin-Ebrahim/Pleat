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
    property var samples: ({})
    readonly property var rows: samples[metric] ?? null
    onVisibleChanged: if (!visible) expanded = false
    spacing: 11

    // Prime each dial once on panel open, then poll only the visible list.
    // A new reader needs two samples, so keep the last complete list meanwhile.
    Instantiator {
        model: root.source.metrics
        delegate: Process {
            id: reader
            required property string modelData
            command: [ResourceFeed.executable, "resource-feed", "--apps", modelData]
            running: root.source.members.includes(modelData)
                && (!root.samples[modelData] || (root.visible && root.metric === modelData))
            stdout: SplitParser {
                onRead: data => {
                    if (!data.trim()) return
                    const rows = JSON.parse(data)
                    if (rows) root.samples = Object.assign({}, root.samples, {[reader.modelData]: rows})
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
    // Keep the launcher in place when the ranking is short or still pending.
    Repeater {
        model: root.expanded ? 10 : 3
        delegate: Item {
            id: row
            required property int index
            readonly property var entry: root.rows?.[index]
            readonly property real amount: entry?.value ?? 0
            width: root.width
            height: 27
            Label {
                visible: !!row.entry
                text: row.entry?.name ?? ""
                color: root.tones.ink
                width: value.x - 6
            }
            Label {
                id: value
                visible: !!row.entry
                anchors.right: parent.right
                text: root.ram ? (row.amount / 1024).toFixed(0) + " MiB" : row.amount.toFixed(1) + "%"
            }
            Rectangle {
                visible: !root.rows
                width: parent.width * .4
                y: 4
                height: 9
                radius: 4
                color: root.tones.line
            }
            Rectangle {
                visible: !!row.entry || !root.rows
                anchors.bottom: parent.bottom
                width: parent.width
                height: 4; radius: 2
                color: root.tones.line
                Rectangle {
                    color: root.source.colors[root.metric]
                    width: parent.width * Math.min(1, row.amount / (root.ram ? root.source.reading.total || 1 : 100))
                    height: parent.height; radius: parent.radius
                }
            }
            Label {
                visible: row.index === 0 && root.rows?.length === 0
                width: parent.width
                wrapMode: Text.Wrap
                text: root.metric === "gpu" ? "No GPU activity reported by apps." : "No active apps reported."
            }
        }
    }
    PanelButton {
        enabled: root.expanded || (root.rows?.length ?? 0) > 3
        width: parent.width
        tones: root.tones
        label: root.expanded ? "Show fewer" : "Show more"
        onActivated: root.expanded = !root.expanded
    }
}

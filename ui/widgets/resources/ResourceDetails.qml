pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property ResourceState source
    readonly property var tones: source.tones
    readonly property var info: source.reading
    readonly property string key: source.metric
    readonly property color metricColor: source.colors[key]
    readonly property bool ram: key === "ram"
    readonly property bool gpu: key === "gpu"
    readonly property bool hasTemperature: !ram && !info.suspended && !info.estimated && Number.isFinite(info.temperature)
    spacing: 9

    function gib(kib) { return Number.isFinite(kib) ? (kib / 1048576).toFixed(1) + " GiB" : "—" }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    component Stat: Item {
        id: stat
        required property string name
        required property string value
        property string sample: ""
        TextMetrics { id: reserve; font: output.font; text: stat.sample }
        readonly property bool stacked: caption.implicitWidth + 5 + Math.max(reserve.advanceWidth, output.implicitWidth) > width
        width: root.width
        height: Math.max(18, output.y + output.height)
        Label { id: caption; text: stat.name }
        Label {
            id: output
            y: stat.stacked ? caption.height : 0
            text: stat.value
            color: root.tones.ink
            anchors.right: parent.right
        }
    }

    component MemoryStat: Stat {
        required property var usedKiB
        required property var totalKiB
        readonly property string capacity: root.gib(totalKiB)
        sample: capacity + " / " + capacity
        value: Number.isFinite(totalKiB) ? root.gib(usedKiB) + " / " + capacity : "—"
    }

    Label {
        width: root.width
        text: root.ram ? root.gib(root.info.total) + " RAM" : root.gpu ? root.info.model || "No GPU readings available"
            : (root.info.model ?? "Processor").replace(/\((R|TM)\)/gi, "").replace(/ CPU @ .*/, "")
        wrapMode: Text.Wrap
    }
    Row {
        width: root.width
        Label {
            id: total
            visible: !root.source.combined
            font.pixelSize: 33
            font.bold: true
            color: Style.readable(root.metricColor, root.tones)
            text: root.source.percentage(root.key)
        }
        Item {
            width: root.width - (total.visible ? total.width : 0)
            height: total.visible ? total.height : 21
            Row {
                visible: root.hasTemperature
                anchors.right: total.visible ? parent.right : undefined
                anchors.baseline: total.visible ? undefined : speed.baseline
                baselineOffset: degrees.baselineOffset
                spacing: 3
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    family: root.tones.family
                    choices: ["󰔏", ""]
                    fallback: "🌡"
                    size: 16
                    tint: root.info.temperature >= 80 ? Style.palette.orange : root.tones.muted
                }
                Label {
                    id: degrees
                    text: root.hasTemperature ? root.info.temperature + " °C" : ""
                    font.pixelSize: speed.font.pixelSize
                    color: root.tones.ink
                }
            }
            Label {
                visible: !root.hasTemperature
                width: parent.width - (total.visible ? 0 : speed.width + 4)
                anchors.verticalCenter: total.visible ? undefined : parent.verticalCenter
                horizontalAlignment: total.visible ? Text.AlignRight : Text.AlignLeft
                text: root.ram ? "Available" : root.info.suspended ? "Suspended" : root.info.estimated ? "Estimated activity"
                    : root.gpu ? "GPU usage" : "CPU usage"
            }
            Label {
                id: speed
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                font.pixelSize: 14
                color: root.tones.ink
                text: root.ram ? root.gib(root.info.available) : Number.isFinite(root.info.mhz) ?
                    (root.info.mhz / 1000).toFixed(2) + " GHz" : ""
            }
        }
    }
    Loader {
        width: parent.width
        sourceComponent: root.ram ? memory : root.gpu ? graphics : processor
    }
    Component {
        id: processor
        Column {
            spacing: 7
            Stat { visible: Number.isFinite(root.info.watts); name: "Package power"; value: (root.info.watts ?? 0).toFixed(1) + " W" }
            Stat {
                name: "CPU load"
                sample: "Thread " + cores.values.length + " · 100%"
                value: {
                    const index = cores.hoveredIndex
                    if (index >= 0 && index < cores.values.length) {
                        const load = cores.values[index]
                        return "Thread " + (index + 1) + " · " + (Number.isFinite(load) ? load + "%" : "—")
                    }
                    if (!cores.values.length) return "—"
                    return cores.values.length === 1 ? "1 thread" : cores.values.length + " threads"
                }
            }
            Grid {
                id: cores
                HoverHandler { id: hover }
                readonly property int hoveredIndex: {
                    if (!hover.hovered || !values.length) return -1
                    // Split each gutter at its midpoint, including between wrapped rows.
                    const pos = hover.point.position
                    const rows = Math.ceil(values.length / columns)
                    const column = Math.floor((pos.x + spacing / 2) * columns / (width + spacing))
                    const row = Math.floor((pos.y + spacing / 2) * rows / (height + spacing))
                    return row * columns + column
                }
                readonly property var values: root.info.cores ?? []
                TextMetrics {
                    id: threadNumber
                    font.family: root.tones.family
                    font.pixelSize: 10
                    text: "8".repeat(String(cores.values.length).length)
                }
                readonly property int cell: Math.max(15, Math.ceil(threadNumber.advanceWidth))
                columns: Math.max(1, Math.min(values.length, Math.floor((root.width + spacing) / (cell + spacing))))
                spacing: 3
                Repeater {
                    model: cores.values.length
                    delegate: Column {
                        id: bar
                        required property int index
                        readonly property var load: cores.values[index]
                        width: (root.width + cores.spacing) / cores.columns - cores.spacing
                        spacing: 4
                        ResourceLevel {
                            id: level
                            targetValue: Number.isFinite(bar.load) ? Math.ceil(bar.load / 10) : -1
                            motionEnabled: bar.visible && root.tones.motionEnabled
                        }
                        Column {
                            spacing: 2
                            Repeater {
                                model: 10
                                delegate: Rectangle {
                                    id: segment
                                    required property int index
                                    width: bar.width; height: 4
                                    radius: 1
                                    color: root.tones.line
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: parent.radius
                                        color: root.metricColor
                                        opacity: Math.max(0, Math.min(1, level.value - (9 - segment.index)))
                                    }
                                }
                            }
                        }
                        Label {
                            width: bar.width
                            horizontalAlignment: Text.AlignHCenter
                            font: threadNumber.font
                            text: String(bar.index + 1)
                        }
                    }
                }
            }
        }
    }
    Component {
        id: memory
        Column {
            spacing: 10
            Row {
                spacing: 2
                Repeater {
                    model: ["used", "reclaimable", "free"]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        width: (root.width - 4) * (root.info[modelData] ?? 0) / (root.info.total || 1)
                        height: 10; radius: 4
                        color: [root.metricColor, Qt.alpha(root.metricColor, 0.45), root.tones.line][index]
                    }
                }
            }
            Stat { name: "In use"; value: root.gib(root.info.used) }
            Stat { name: "Reclaimable"; value: root.gib(root.info.reclaimable) }
            Stat { name: "Free"; value: root.gib(root.info.free) }
            MemoryStat {
                name: "Swap"
                usedKiB: root.info.swap
                totalKiB: root.info.swapTotal
            }
        }
    }
    Component {
        id: graphics
        Column {
            spacing: 9
            MemoryStat {
                visible: !!root.info.capacity && Number.isFinite(root.info.vram)
                name: "Video memory"
                usedKiB: root.info.vram * 1024
                totalKiB: root.info.capacity * 1024
            }
            Stat { visible: Number.isFinite(root.info.watts); name: "Power"; value: root.info.watts + " W" }
            Stat { visible: Number.isFinite(root.info.fan); name: "Fan"; value: root.info.fan + " RPM" }
            Label {
                width: root.width
                wrapMode: Text.Wrap
                visible: !!root.info.estimated || !Number.isFinite(root.info.percent)
                text: root.info.estimated ? "Shows time outside the GPU’s RC6 sleep state." : "GPU usage unavailable"
            }
        }
    }
}

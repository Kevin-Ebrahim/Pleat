pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property ResourceState source
    readonly property var tones: source.tones
    property int seconds: 60
    property var paused: null
    property int cursor: -1
    readonly property var history: paused ?? ResourceFeed.history
    readonly property real endTime: history[history.length - 1]?.time ?? 0
    readonly property var points: history.filter(p => p.time >= endTime - seconds * 1000)
    readonly property real span: Math.max(1, endTime - (points[0]?.time ?? 0))
    readonly property var current: points[cursor] ?? points[points.length - 1]
    spacing: 12

    function stamp(ms) { return Qt.formatTime(new Date(ms), "HH:mm:ss") }
    function select(i) {
        if (!paused) paused = history
        cursor = Math.min(points.length - 1, Math.max(0, i))
    }
    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
    }
    SegmentedControl {
        width: parent.width
        tones: root.tones
        labels: ["1 minute", "5 minutes"]
        selectedIndex: root.seconds === 60 ? 0 : 1
        onChosen: index => {
            root.cursor = -1
            root.seconds = index ? 300 : 60
        }
    }
    Item {
        width: parent.width
        height: chart.implicitHeight
        Column {
            id: chart
            width: parent.width
            spacing: 12
            Repeater {
                model: root.source.members
                delegate: Column {
                    id: strip
                    required property string modelData
                    readonly property color tint: root.source.colors[modelData]
                    readonly property var value: root.current?.[modelData]
                    width: chart.width
                    spacing: 5
                    Item {
                        width: parent.width
                        height: 20
                        Label {
                            text: strip.modelData.toUpperCase()
                            color: root.tones.ink
                            font.bold: true
                            font.pixelSize: 14
                        }
                        Label {
                            anchors.right: parent.right
                            anchors.rightMargin: 48
                            text: plot.points.length ? "Peak " + Math.max(...plot.points.map(p => p[1])) + "%" : ""
                        }
                        Label {
                            anchors.right: parent.right
                            color: Style.readable(strip.tint, root.tones)
                            font.bold: true
                            font.pixelSize: 14
                            text: Number.isFinite(strip.value) ? strip.value + "%" : "—"
                        }
                    }
                    PercentageTrace {
                        id: plot
                        width: parent.width
                        height: root.source.combined ? 40 : 72
                        tones: root.tones
                        accent: strip.tint
                        span: root.span
                        now: root.endTime
                        maxGap: 3000
                        points: root.points.filter(p => Number.isFinite(p[strip.modelData]))
                            .map(p => [p.time, p[strip.modelData]])
                        Item {
                            visible: !root.paused || root.cursor >= 0
                            x: plot.xPos([root.current?.time ?? 0])
                            height: parent.height
                            Rectangle {
                                visible: root.cursor >= 0
                                width: 1; height: parent.height
                                color: root.tones.muted
                            }
                            Rectangle {
                                visible: Number.isFinite(strip.value)
                                width: root.paused ? 7 : 6
                                height: width; radius: width / 2
                                x: -radius; y: plot.yPos([0, strip.value ?? 0]) - radius
                                color: strip.tint
                            }
                        }
                        Label {
                            anchors.centerIn: parent
                            visible: !plot.points.length
                            text: "No readings yet"
                        }
                    }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: root.points.length > 1
            hoverEnabled: true
            activeFocusOnTab: enabled
            cursorShape: Qt.CrossCursor
            Accessible.name: "Inspect usage history"
            Accessible.role: Accessible.Slider
            function step(delta) { root.select((root.cursor < 0 ? root.points.length - 1 : root.cursor) + delta) }
            Keys.onLeftPressed: step(-1)
            Keys.onRightPressed: step(1)
            Accessible.onDecreaseAction: step(-1)
            Accessible.onIncreaseAction: step(1)
            function inspect(x) {
                const target = root.endTime - root.span * (1 - x / width)
                let index = 0
                while (index + 1 < root.points.length && (root.points[index].time + root.points[index+1].time) / 2 < target) index++
                root.select(index)
            }
            onPressed: mouse => inspect(mouse.x)
            onPositionChanged: mouse => { if (pressed) inspect(mouse.x) }
            FocusRing { tones: root.tones }
        }
    }
    Item {
        width: parent.width; height: pause.height
        Label {
            anchors.verticalCenter: parent.verticalCenter
            width: pause.x - 4
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            text: !root.current ? "" : root.cursor >= 0 ? root.stamp(root.current.time)
                : root.stamp(root.points[0].time) + " – " + root.stamp(root.endTime)
        }
        PanelIconButton {
            id: pause
            anchors.right: parent.right
            tones: root.tones
            secondary: true
            label: root.paused ? "Resume" : "Pause"
            icon: root.paused ? "󰐊" : "󰏤"
            fallback: root.paused ? "▶" : "Ⅱ"
            onActivated: {
                root.cursor = -1
                root.paused = root.paused ? null : root.history
            }
        }
    }
}

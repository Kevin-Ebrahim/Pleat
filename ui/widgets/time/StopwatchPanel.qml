pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "Duration.js" as Duration

Column {
    id: root
    required property var watch
    readonly property var tones: watch.tones
    spacing: 14

    // The saved values are cumulative. Compare splits once per lap, at
    // the same precision as the displayed times.
    function split(index) {
        return watch.laps[index] - (watch.laps[index - 1] ?? 0)
    }
    readonly property int fastest: {
        if (watch.laps.length < 2) return -1
        let best = 0
        for (let i = 1; i < watch.laps.length; ++i)
            if (Math.floor(split(i) / 10) < Math.floor(split(best) / 10)) best = i
        return best
    }

    Text {
        id: reading
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        font.family: root.tones.family
        font.pixelSize: 36
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 19
        font.bold: true
        color: root.watch.running ? root.tones.accent : root.tones.ink
        property double sample: 0
        text: Duration.stopwatch(root.watch.running ? sample : root.watch.base)
        Timer {
            running: root.visible && root.watch.running
            interval: 32
            repeat: true
            triggeredOnStart: true
            onTriggered: reading.sample = root.watch.read()
        }
    }
    TimeActions {
        width: root.width
        counter: root.watch
        secondaryLabel: root.watch.running ? "Lap" : "Reset"
        onSecondaryActivated: root.watch.running ? root.watch.lap() : root.watch.reset()
    }

    readonly property real nameWidth: Math.max(46, width * 0.22)
    component Label: Text {
        anchors.verticalCenter: parent.verticalCenter
        font.family: root.tones.family
        font.pixelSize: root.width < 260 ? 11 : 12
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 8
        color: root.tones.muted
        horizontalAlignment: Text.AlignRight
        width: (root.width - root.nameWidth - 20) / 2
    }
    component Split: Label { x: root.nameWidth + 8 }
    component Total: Label { anchors.right: parent.right; anchors.rightMargin: 4 }

    Column {
        visible: history.count > 0
        width: root.width
        Rectangle { width: parent.width; height: 1; color: root.tones.line }
        Item {
            width: parent.width; height: 28
            Split { text: "Lap time" }
            Total { text: "Total" }
        }
        ListView {
            id: history
            width: parent.width
            height: Math.min(count, 5) * 34
            model: root.watch.laps.length
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            activeFocusOnTab: true
            PanelScroll on contentY { id: motion; widget: root.watch }
            onCurrentIndexChanged: motion.stop()
            onCountChanged: {
                motion.stop()
                currentIndex = 0
                positionViewAtBeginning()
            }
            delegate: Item {
                id: lap
                required property int index
                readonly property int number: root.watch.laps.length - index
                readonly property bool best: number - 1 === root.fastest
                readonly property real total: root.watch.laps[number - 1] ?? 0
                width: history.width; height: 34
                FocusRing { tones: root.tones; enabled: history.activeFocus && lap.ListView.isCurrentItem; visible: enabled }
                Label {
                    width: root.nameWidth - 4
                    x: 4
                    text: "Lap " + lap.number
                    horizontalAlignment: Text.AlignLeft
                }
                Rectangle {
                    x: root.nameWidth + 1
                    anchors.verticalCenter: parent.verticalCenter
                    width: 5; height: 5; radius: 1
                    rotation: 45
                    color: root.tones.accent
                    opacity: lap.best ? 1 : 0
                    HoverFade on opacity { enabled: root.tones.motionEnabled }
                }
                ColorFade {
                    id: splitTint
                    motionEnabled: root.tones.motionEnabled
                    target: lap.best ? Style.readable(root.tones.accent, root.tones) : root.tones.ink
                }
                Split {
                    font.bold: lap.best
                    color: splitTint.value
                    text: Duration.stopwatch(root.split(lap.number - 1))
                }
                Total {
                    color: root.tones.ink
                    text: Duration.stopwatch(lap.total)
                }
            }
        }
    }
}

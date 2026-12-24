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
    Row {
        spacing: 8
        PanelButton {
            width: (root.width - 8) / 2; height: 36
            tones: root.tones
            secondary: true
            label: root.watch.running ? "Lap" : "Reset"
            enabled: root.watch.active
            onActivated: root.watch.running ? root.watch.lap() : root.watch.reset()
        }
        PanelButton {
            width: (root.width - 8) / 2; height: 36
            tones: root.tones
            label: root.watch.running ? "Pause" : root.watch.active ? "Resume" : "Start"
            primary: true
            onActivated: root.watch.toggle()
        }
    }
    Rectangle { visible: history.visible; width: parent.width; height: 1; color: root.tones.line }
    ListView {
        id: history
        width: parent.width
        visible: count > 0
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
            readonly property real nameWidth: Math.max(46, width * 0.22)
            readonly property int number: root.watch.laps.length - index
            readonly property real total: root.watch.laps[number - 1] ?? 0
            width: history.width; height: 34
            FocusRing { tones: root.tones; enabled: history.activeFocus && lap.ListView.isCurrentItem; visible: enabled }
            component Label: Text {
                anchors.verticalCenter: parent.verticalCenter
                font.family: root.tones.family
                font.pixelSize: root.width < 260 ? 11 : 12
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 8
                color: root.tones.ink
                horizontalAlignment: Text.AlignRight
                width: (lap.width - lap.nameWidth - 20) / 2
            }
            Label {
                width: lap.nameWidth
                x: 4
                text: "Lap " + lap.number
                horizontalAlignment: Text.AlignLeft
                color: root.tones.muted
            }
            Label {
                x: lap.nameWidth + 8
                font.bold: lap.number - 1 === root.fastest
                color: font.bold ? Style.readable(root.tones.accent, root.tones) : root.tones.ink
                text: Duration.stopwatch(root.split(lap.number - 1))
            }
            Label {
                anchors.right: parent.right; anchors.rightMargin: 4
                text: Duration.stopwatch(lap.total)
            }
        }
    }
}

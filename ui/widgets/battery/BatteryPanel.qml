pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    property var tones: Style
    required property var info
    required property PowerProfileState power
    readonly property color accent: tones.accent
    readonly property bool flowing: info.charging || info.discharging
    readonly property string rate: flowing && info.watts >= 0.1 ? info.watts.toFixed(1) + " W" : ""
    readonly property string statusLine: rate ? info.status + " · " + rate : info.status
    readonly property bool narrow: width < 265
    implicitHeight: profiles.y + Math.max(48, profiles.implicitHeight)

    function estimate(seconds) {
        if (!seconds) return "Estimating…"
        const minutes = Math.max(1, Math.round(seconds / 60))
        const hours = Math.floor(minutes / 60)
        const rest = minutes % 60
        const time = hours ? hours + "h" + (rest ? " " + rest + "m" : "") : rest + "m"
        return time + (info.charging ? " to full" : " left")
    }

    Text {
        id: charge
        font.family: root.tones.family
        font.pixelSize: root.narrow ? 25 : 32
        font.bold: true
        color: root.accent
        text: root.info.percent + "%"
    }
    TextMetrics {
        id: combined
        font.family: root.tones.family
        font.pixelSize: root.narrow ? 12 : 14
        text: root.statusLine
    }
    Column {
        id: summary
        anchors.right: parent.right
        width: parent.width - charge.implicitWidth - 6
        spacing: 2
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignRight
            font: combined.font
            color: root.tones.ink
            text: root.rate && combined.advanceWidth > summary.width
                  ? root.info.status + "\n" + root.rate : root.statusLine
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignRight
            font.family: root.tones.family
            font.pixelSize: root.narrow ? 11 : 12
            color: root.tones.muted
            text: root.flowing ? root.estimate(root.info.seconds)
                               : root.info.onBattery ? "On battery" : "Plugged in"
        }
    }
    Item {
        id: meter
        y: Math.max(54, summary.height + 8)
        width: parent.width; height: 13
        Repeater {
            model: 40
            delegate: Rectangle {
                required property int index
                x: Math.round(index * meter.width / 40)
                width: Math.round((index + 1) * meter.width / 40) - x - 2
                height: meter.height
                radius: 2
                color: index < Math.round(root.info.percent * 0.4) ? root.accent : root.tones.line
            }
        }
    }
    Text {
        id: energy
        y: meter.y + meter.height + 11
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        text: root.info.capacity > 0
              ? root.info.energy.toFixed(1) + " / " + root.info.capacity.toFixed(1) + " Wh" : ""
    }
    Text {
        anchors.right: parent.right
        y: energy.y
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        text: root.info.health !== null ? "Health " + root.info.health + "%" : ""
    }
    Rectangle {
        id: divider
        width: parent.width; height: 1; y: energy.y + 33
        color: root.tones.line
    }
    ChoiceList {
        id: profiles
        y: divider.y + 17
        width: parent.width
        title: "Power profile"
        tones: root.tones
        options: root.power.options
        current: root.power.current
        message: root.power.message
        busy: root.power.busy
        onChosen: value => root.power.choose(value)
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Item {
    id: root
    property var tones: Style
    required property var info
    required property PowerProfileState power
    required property string device
    required property string symbol
    readonly property bool narrow: width < 265
    readonly property bool flowing: info.charging || info.discharging
    readonly property bool estimated: flowing && info.seconds > 0
    readonly property bool low: info.discharging && info.percent <= 15
    readonly property color accent: !low ? tones.accent : info.percent <= 5
                                   ? Style.config.theme.palette.red : Style.config.theme.palette.yellow
    readonly property string status: low ? (info.percent <= 5 ? "Critical" : "Low battery")
                                    : info.discharging ? "On battery" : info.status
    property bool expanded: false
    property real reveal: 0
    property real graphOpacity: 0
    property real metricsOpacity: 0
    implicitHeight: disclosure.y + disclosure.height + details.height * (Style.reduced ? Number(details.active) : reveal)

    function toggle(pointer) {
        unfold.stop()
        expanded = !expanded
        if (pointer && tones.motionEnabled) unfold.start()
        else reveal = graphOpacity = metricsOpacity = Number(expanded)
    }

    ParallelAnimation {
        id: unfold
        NumberAnimation {
            target: root; property: "reveal"; to: Number(root.expanded)
            duration: Style.reduced ? 0 : root.expanded ? 200 : Style.navigationMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
        }
        NumberAnimation {
            target: root; property: "graphOpacity"; to: Number(root.expanded)
            duration: !Style.reduced && root.expanded ? Style.navigationMs : Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
        SequentialAnimation {
            PauseAnimation { duration: root.expanded && !Style.reduced ? 30 : 0 }
            NumberAnimation {
                target: root; property: "metricsOpacity"; to: Number(root.expanded)
                duration: !Style.reduced && root.expanded ? Style.navigationMs : Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
    }

    function estimate(seconds) {
        if (!seconds) return "Estimating…"
        const minutes = Math.max(1, Math.round(seconds / 60))
        const hours = Math.floor(minutes / 60)
        const rest = minutes % 60
        const time = hours ? hours + "h" + (rest ? " " + rest + "m" : "") : rest + " min"
        return time + (info.charging ? " to full" : " left")
    }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: root.narrow ? 11 : 12
        color: root.tones.muted
    }

    SystemClock { id: clock; precision: SystemClock.Minutes }
    Label {
        id: charge
        anchors.verticalCenter: summary.verticalCenter
        font.pixelSize: root.narrow ? 25 : 33
        font.bold: true
        color: root.accent
        text: root.info.percent + "%"
    }
    Column {
        id: summary
        anchors.right: parent.right
        spacing: 2
        Row {
            anchors.right: parent.right
            spacing: 4
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                icon: root.symbol
                fallback: "B"
                tint: root.accent
                size: 14
            }
            Label { text: root.status }
        }
        Label {
            anchors.right: parent.right
            font.pixelSize: root.narrow ? 13 : 15
            color: root.tones.ink
            text: root.flowing ? root.estimate(root.info.seconds)
                               : root.info.onBattery ? "On battery" : "Plugged in"
        }
    }
    Item {
        id: meter
        y: summary.height + 15
        width: parent.width; height: 12
        Repeater {
            model: 40
            delegate: Rectangle {
                required property int index
                x: Math.round(index * meter.width / 40)
                width: Math.round((index + 1) * meter.width / 40) - x - (root.narrow ? 2 : 3)
                height: meter.height
                radius: width / 2
                color: index < Math.round(root.info.percent * 0.4) ? root.accent : root.tones.line
            }
        }
    }
    Item {
        id: metrics
        width: parent.width
        y: meter.y + meter.height
        height: root.flowing ? 26 : 0
        Label {
            anchors.bottom: parent.bottom
            text: root.estimated ? (root.info.charging ? "Full by " : "Until ")
                + Qt.formatTime(new Date(clock.date.getTime() + root.info.seconds * 1000), "HH:mm") : ""
        }
        Label {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            text: root.flowing && root.info.watts >= 0.1
                ? root.info.watts.toFixed(1) + (root.info.charging ? " W in" : " W out") : ""
        }
    }
    Rectangle {
        id: divider
        width: parent.width; height: 1; y: metrics.y + metrics.height + 15
        color: root.tones.line
    }
    PowerProfileSelector {
        id: profiles
        y: divider.y + 9
        width: parent.width
        tones: root.tones
        power: root.power
    }
    MouseArea {
        id: disclosure
        y: profiles.y + profiles.height + 3
        width: parent.width; height: 34
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: "Battery details"
        Accessible.expandable: true
        Accessible.expanded: root.expanded
        Accessible.onPressAction: root.toggle(false)
        Keys.onReturnPressed: root.toggle(false)
        Keys.onEnterPressed: root.toggle(false)
        Keys.onSpacePressed: root.toggle(false)
        onClicked: root.toggle(true)

        Rectangle {
            anchors.fill: parent
            radius: 9
            color: disclosure.containsMouse ? root.tones.line : "transparent"
            Behavior on color {
                enabled: root.tones.motionEnabled && !disclosure.activeFocus
                ColorAnimation { duration: Style.feedbackMs }
            }
        }
        FocusRing { tones: root.tones }
        Row {
            anchors.centerIn: parent
            spacing: 5
            opacity: disclosure.pressed ? 0.75 : 1
            Label { text: root.expanded ? "Hide details" : "Show details" }
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                icon: "󰅀"
                fallback: "v"
                size: 15
                tint: root.tones.muted
                rotation: 180 * (Style.reduced ? Number(root.expanded) : root.reveal)
            }
        }
    }
    Loader {
        id: details
        y: disclosure.y + disclosure.height
        width: parent.width
        active: root.expanded || root.reveal > 0 || root.graphOpacity > 0
        enabled: root.expanded
        sourceComponent: BatteryDetails {
            graphOpacity: root.graphOpacity
            metricsOpacity: root.metricsOpacity
            device: root.device
            info: root.info
            tones: root.tones
            accent: root.accent
        }
    }
}

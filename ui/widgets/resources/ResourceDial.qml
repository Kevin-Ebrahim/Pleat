pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: dial
    required property color accent
    required property color track
    required property var percent
    required property bool motionEnabled
    property bool small: false
    width: small ? 25 : 66
    height: small ? 24 : 58
    readonly property real stroke: small ? 2.6 : 5
    readonly property real radius: width * 0.425
    readonly property real targetSweep: Number.isFinite(percent) ? percent * 2.7 : -1
    readonly property bool animate: visible && motionEnabled && !Style.reduced
    property real sweep: -1

    // The first sample and gaps have no previous reading to interpolate from.
    function updateSweep() {
        transition.stop()
        if (animate && sweep >= 0 && targetSweep >= 0 && sweep !== targetSweep) {
            transition.to = targetSweep
            transition.start()
        } else sweep = targetSweep
    }
    onTargetSweepChanged: updateSweep()
    onAnimateChanged: if (!animate) updateSweep()
    NumberAnimation {
        id: transition
        target: dial
        property: "sweep"
        duration: Style.navigationMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.hoverEase
    }

    component Arc: Canvas {
        required property color ink
        required property real start
        required property real end
        width: dial.width
        height: width
        onInkChanged: requestPaint()
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            ctx.lineWidth = dial.stroke
            ctx.lineCap = "round"
            ctx.strokeStyle = ink
            ctx.beginPath()
            ctx.arc(width / 2, height / 2, dial.radius, start * Math.PI / 180, end * Math.PI / 180)
            ctx.stroke()
        }
    }
    Arc { ink: dial.track; start: 135; end: 405 }

    // Rotate two prepainted arcs through a half-plane each. Only their
    // transforms change between samples, even when the direction reverses.
    component Segment: Item {
        id: segment
        required property real offset
        width: dial.width
        height: width
        rotation: offset - 45
        visible: dial.sweep > offset
        Item {
            width: parent.width
            height: width / 2
            clip: true
            Arc {
                ink: dial.accent
                start: 180
                end: 315
                rotation: Math.min(0, dial.sweep - segment.offset - 135)
            }
        }
        Rectangle {
            visible: segment.offset === 0
            x: parent.width / 2 - dial.radius - width / 2
            y: (parent.height - height) / 2
            width: dial.stroke
            height: width
            radius: width / 2
            color: dial.accent
        }
    }
    Segment { offset: 0 }
    Segment { offset: 135 }
    Rectangle {
        visible: dial.small && dial.targetSweep < 0
        anchors.horizontalCenter: parent.horizontalCenter
        y: dial.height - 4
        width: dial.width * .3
        height: 2
        color: dial.accent
    }
}

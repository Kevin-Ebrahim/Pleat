pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    required property var tones
    required property var hours
    required property int selected
    required property bool today
    required property string description
    signal inspected(int index)
    function focusChart() { input.forceActiveFocus() }
    implicitHeight: 142

    readonly property int count: hours.length
    readonly property real step: (width - 30) / Math.max(1, count - 1)
    readonly property real low: Math.min(...hours.map(h => h.temperature))
    readonly property real high: Math.max(...hours.map(h => h.temperature))
    readonly property int stride: Math.max(1, Math.ceil(31 / Math.max(1, step)))
    function xAt(i) { return count === 1 ? width / 2 : 15 + step * i }
    function yAt(i) {
        return !hours[i] || high === low ? 39 : 12 + (high - hours[i].temperature) * 54 / (high - low)
    }

    Canvas {
        id: trace
        width: parent.width; height: 74
        readonly property color paper: root.tones.paper
        onPaperChanged: requestPaint()
        onWidthChanged: requestPaint()
        onVisibleChanged: if (visible) requestPaint()
        Connections {
            target: root
            function onHoursChanged() { trace.requestPaint() }
        }
        Connections {
            target: Style
            function onWarmChanged() { trace.requestPaint() }
            function onCoolChanged() { trace.requestPaint() }
        }
        onPaint: {
            const ctx = getContext("2d")
            ctx.clearRect(0, 0, width, height)
            if (root.count < 2 || width <= 30) return
            const sky = ctx.createLinearGradient(0, 0, width, 0)
            sky.addColorStop(0, "transparent")
            for (let i = 0; i < root.count; ++i) {
                const tint = root.hours[i].daylight ? Style.warm : Style.cool
                sky.addColorStop(root.xAt(i) / width, Qt.alpha(tint, 0.12))
            }
            sky.addColorStop(1, "transparent")
            ctx.fillStyle = sky
            ctx.fillRect(0, 0, width, height)
            const fade = ctx.createLinearGradient(0, 0, 0, height)
            fade.addColorStop(0, paper)
            fade.addColorStop(0.35, Qt.alpha(paper, 0))
            fade.addColorStop(0.65, Qt.alpha(paper, 0))
            fade.addColorStop(1, paper)
            ctx.fillStyle = fade
            ctx.fillRect(0, 0, width, height)

            ctx.strokeStyle = Style.warm
            ctx.lineWidth = 2
            ctx.beginPath()
            ctx.moveTo(root.xAt(0), root.yAt(0))
            for (let i = 1; i < root.count; ++i) {
                const mid = root.xAt(i) - root.step / 2
                ctx.bezierCurveTo(mid, root.yAt(i - 1), mid, root.yAt(i), root.xAt(i), root.yAt(i))
            }
            ctx.stroke()
        }
    }
    Repeater {
        model: root.count
        delegate: Item {
            id: point
            required property int index
            readonly property var reading: root.hours[index]
            readonly property bool chosen: index === root.selected
            x: root.xAt(index)
            Rectangle {
                visible: point.chosen
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(26, root.step * 0.88); height: 120; radius: 10
                color: Qt.alpha(root.tones.accent, 0.18)
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: point.chosen ? 9 : root.step < 16 ? 4 : 6
                height: width; radius: width / 2
                y: root.yAt(point.index) - radius
                border.width: point.chosen ? 2 : 1.5
                border.color: Style.warm
                color: root.tones.paper
            }
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(10, root.step * 0.56)
                height: Math.max(2, (point.reading?.chance ?? 0) * 0.42)
                y: 116 - height; radius: width / 2
                visible: point.reading?.chance != null
                color: Style.cool
                opacity: point.chosen ? 1 : 0.5
            }
            Text {
                y: 125
                visible: point.index % root.stride === 0
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.today && !point.index ? "Now" : String(point.reading?.hour).padStart(2, "0")
                font.family: root.tones.family
                font.pixelSize: 11
                font.bold: point.chosen
                color: point.chosen ? root.tones.accent : root.tones.muted
            }
        }
    }
    MouseArea {
        id: input
        property bool pointerFocus: false
        anchors.fill: parent
        hoverEnabled: true
        activeFocusOnTab: true
        onActiveFocusChanged: if (!activeFocus) pointerFocus = false
        cursorShape: root.count > 1 ? Qt.SizeHorCursor : Qt.ArrowCursor
        Accessible.role: Accessible.Slider
        Accessible.name: "Hourly forecast"
        Accessible.description: root.description
        Accessible.onDecreaseAction: move(-1)
        Accessible.onIncreaseAction: move(1)
        function move(delta) {
            pointerFocus = false
            root.inspected(Math.max(0, Math.min(root.count - 1, root.selected + delta)))
        }
        Keys.onLeftPressed: move(-1)
        Keys.onRightPressed: move(1)
        Keys.onPressed: event => {
            if (event.key !== Qt.Key_Home && event.key !== Qt.Key_End) return
            pointerFocus = false
            root.inspected(event.key === Qt.Key_Home ? 0 : root.count - 1)
            event.accepted = true
        }
        function inspect(x) {
            const index = Math.round((x - 15) / Math.max(1, root.step))
            const next = Math.max(0, Math.min(root.count - 1, index))
            if (next !== root.selected) root.inspected(next)
        }
        onPressed: mouse => {
            pointerFocus = true
            forceActiveFocus()
            inspect(mouse.x)
        }
        onPositionChanged: mouse => inspect(mouse.x)
        FocusRing { tones: root.tones; enabled: !input.pointerFocus; anchors.margins: -3 }
    }
}

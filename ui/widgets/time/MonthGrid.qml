pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "../../components/Scroll.js" as Scroll

Column {
    id: root
    required property var tones
    required property date today
    required property bool sunday
    property var picked: null
    readonly property date selected: picked ?? today
    readonly property int year: selected.getFullYear()
    readonly property int month: selected.getMonth()
    readonly property int offset: (new Date(year, month, 1).getDay() + (sunday ? 0 : 6)) % 7
    // Keep the panel height stable across months.
    readonly property int rows: 6
    readonly property int step: Math.min(37, Math.floor(width / 7))
    readonly property bool away: !sameDay(today, selected)
    spacing: 4

    function sameDay(a, b) {
        return a.getDate() === b.getDate() && a.getMonth() === b.getMonth() && a.getFullYear() === b.getFullYear()
    }
    function focusDates() { grid.forceActiveFocus() }
    function reset(pointer) {
        choose(today, pointer)
        if (!pointer) focusDates()
    }
    function choose(day, pointer) {
        grid.keyboardNavigation = !pointer
        const difference = 12 * (day.getFullYear() - year) + day.getMonth() - month
        const moving = transition.running
        transition.stop()
        picked = sameDay(day, today) ? null : day
        if (pointer && difference && tones.motionEnabled && !Style.reduced) {
            if (!moving) {
                grid.x = difference > 0 ? 14 : -14
                grid.opacity = 0.6
            }
            transition.start()
        } else {
            grid.x = 0
            grid.opacity = 1
        }
    }
    function browse(delta, pointer) {
        const last = new Date(year, month + delta + 1, 0).getDate()
        choose(new Date(year, month + delta, Math.min(selected.getDate(), last), 12), pointer)
    }
    function shift(days) { choose(new Date(year, month, selected.getDate() + days, 12), false) }

    Item {
        width: parent.width; height: 32
        Text {
            width: (resetButton.visible ? resetButton.x : previous.x) - 4; height: parent.height
            verticalAlignment: Text.AlignVCenter
            font.family: root.tones.family
            font.pixelSize: 14
            font.bold: true
            color: root.tones.ink
            text: Qt.formatDate(root.selected, width < 119 ? "MMM yyyy" : "MMMM yyyy")
            elide: Text.ElideRight
        }
        PanelButton {
            id: resetButton
            anchors.right: previous.left
            visible: root.away
            height: parent.height
            label: "Today"
            tones: root.tones
            labelColor: tones.accent
            onActivated: byPointer => root.reset(byPointer)
        }
        PanelIconButton {
            id: previous
            anchors.right: next.left
            tones: root.tones
            label: "Previous month"
            icon: "󰅁"; fallback: "‹"
            onActivated: byPointer => root.browse(-1, byPointer)
        }
        PanelIconButton {
            id: next
            anchors.right: parent.right
            tones: root.tones
            label: "Next month"
            icon: "󰅂"; fallback: "›"
            onActivated: byPointer => root.browse(1, byPointer)
        }
    }
    Item {
        width: parent.width; height: 24
        Repeater {
            model: 7
            Text {
                required property int index
                width: parent.width / 7
                x: index * width
                height: parent.height
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignHCenter
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.muted
                text: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"][(index + (root.sunday ? 6 : 0)) % 7]
            }
        }
    }

    ParallelAnimation {
        id: transition
        NumberAnimation {
            target: grid; property: "x"; to: 0
            duration: 175
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
        NumberAnimation { target: grid; property: "opacity"; to: 1; duration: 120 }
    }
    Item {
        width: parent.width; height: root.rows * root.step
        clip: true
        WheelHandler {
            id: navigation
            property real wheelRemainder: 0
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const months = Scroll.navigationSteps(navigation, event.angleDelta.y, event.pixelDelta.y, event.phase, 64)
                if (!months) return
                if (Scroll.precise(event.angleDelta.y, event.phase)) {
                    wheelRemainder = 0
                    root.browse(Math.sign(months), true)
                } else root.browse(months, true)
            }
        }
        Item {
            id: grid
            width: parent.width; height: parent.height
            activeFocusOnTab: true
            property bool keyboardNavigation: false
            onActiveFocusChanged: keyboardNavigation = activeFocus
            HoverHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                readonly property point cursorPosition: point.scenePosition
                onCursorPositionChanged: grid.keyboardNavigation = false
            }
            Accessible.role: Accessible.Table
            Accessible.name: Qt.formatDate(root.selected, "dddd, d MMMM yyyy")
            Keys.onLeftPressed: root.shift(-1)
            Keys.onRightPressed: root.shift(1)
            Keys.onUpPressed: root.shift(-7)
            Keys.onDownPressed: root.shift(7)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_PageUp) root.browse(-1, false)
                else if (event.key === Qt.Key_PageDown) root.browse(1, false)
                else if (event.key === Qt.Key_Home) root.choose(root.today, false)
                else return
                event.accepted = true
            }
            Repeater {
                model: 7 * root.rows
                delegate: MouseArea {
                    id: cell
                    required property int index
                    readonly property date day: new Date(root.year, root.month, index - root.offset + 1, 12)
                    readonly property bool current: root.sameDay(day, root.today)
                    readonly property bool selected: root.sameDay(day, root.selected)
                    width: grid.width / 7; height: root.step
                    x: (index % 7) * width; y: Math.floor(index / 7) * height
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    Accessible.role: Accessible.Button
                    Accessible.name: Qt.formatDate(day, "dddd, d MMMM yyyy")
                    Accessible.selected: selected
                    Accessible.onPressAction: root.choose(day, false)
                    onClicked: root.choose(day, true)
                    PressFace {
                        anchors.fill: parent
                        motionEnabled: root.tones.motionEnabled
                        down: cell.pressed && cell.containsMouse
                        Rectangle {
                            anchors.centerIn: parent
                            width: root.step - 2; height: width; radius: width / 2
                            color: colorFade.value
                            ColorFade {
                                id: colorFade
                                motionEnabled: root.tones.motionEnabled && !grid.keyboardNavigation && !transition.running
                                target: cell.selected ? root.tones.accent
                                    : cell.containsMouse && !grid.keyboardNavigation ? root.tones.line : "transparent"
                            }
                            border.width: grid.activeFocus && grid.keyboardNavigation && cell.selected ? root.tones.focusWidth : 0
                            border.color: root.tones.ink
                        }
                        Rectangle {
                            visible: cell.current && !cell.selected
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 3
                            width: 4; height: 4; radius: 2
                            color: Style.warm
                        }
                        Text {
                            anchors.centerIn: parent
                            text: cell.day.getDate()
                            font.family: root.tones.family
                            font.pixelSize: 13
                            font.bold: cell.current || cell.selected
                            color: cell.selected ? root.tones.paper : cell.current ? Style.readable(Style.warm, root.tones) : root.tones.ink
                            opacity: cell.day.getMonth() === root.month ? 1 : 0.42
                        }
                    }
                }
            }
        }
    }
}

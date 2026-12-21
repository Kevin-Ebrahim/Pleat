pragma ComponentBehavior: Bound
import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    required property var labels
    required property int selectedIndex
    property bool accented: false
    signal chosen(int index)
    height: 34
    color: Qt.alpha(tones.ink, 0.045)
    radius: 10

    Rectangle {
        id: thumb
        x: 3 + root.selectedIndex * width; y: 3
        width: (parent.width - 6) / Math.max(1, root.labels.length); height: 28
        radius: 8
        color: root.accented ? Qt.alpha(root.tones.accent, 0.20) : Qt.alpha(root.tones.ink, 0.105)
        Behavior on x {
            enabled: root.byPointer && root.tones.motionEnabled && !Style.reduced
            NumberAnimation {
                duration: Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
    }
    property bool byPointer: false
    Repeater {
        id: buttons
        model: root.labels.length
        delegate: PanelButton {
            required property int index
            x: 3 + index * width; y: 3
            width: thumb.width; height: 28
            tones: root.tones
            label: root.labels[index]
            labelColor: root.accented && Accessible.selected ? root.tones.accent : root.tones.ink
            fontSize: width < 85 ? 12 : 13
            labelOpacity: Accessible.selected ? 1 : 0.8
            activeFocusOnTab: enabled && Accessible.selected
            Accessible.role: Accessible.PageTab
            Accessible.selected: root.selectedIndex === index
            function move(step) {
                const next = buttons.itemAt((index + step + buttons.count) % buttons.count) as PanelButton
                if (next) {
                    next.forceActiveFocus()
                    next.activated(false)
                }
            }
            Keys.onLeftPressed: move(-1)
            Keys.onRightPressed: move(1)
            onActivated: byPointer => {
                if (Accessible.selected) return
                root.byPointer = byPointer
                root.chosen(index)
                root.byPointer = false
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    required property var labels
    required property int selectedIndex
    property bool accented: false
    property bool compact: false
    property var accessibleLabels: labels
    property real indicatorPosition: selectedIndex
    readonly property real inset: compact ? 0 : 3
    readonly property real stepWidth: (width - 2 * inset) / Math.max(1, labels.length)
    signal chosen(int index, bool byPointer)
    opacity: enabled ? 1 : 0.45
    height: compact ? 30 : 34
    color: compact ? "transparent" : Qt.alpha(tones.ink, 0.045)
    radius: 10

    Rectangle {
        id: thumb
        x: root.inset + root.indicatorPosition * root.stepWidth
        y: (root.height - height) / 2
        width: root.stepWidth - (root.compact ? 2 : 0)
        height: root.compact ? 23 : 28
        radius: root.compact ? 6 : 8
        color: root.accented ? Qt.alpha(root.tones.accent, 0.20) : Qt.alpha(root.tones.ink, 0.105)
        Behavior on x {
            enabled: !root.compact && root.animateSelection && root.tones.motionEnabled && !Style.reduced
            NumberAnimation {
                duration: Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
    }
    // Leave focus outside the group alone. When it is inside, follow even
    // selections made by pointer, accessibility actions or service updates.
    onSelectedIndexChanged: {
        if (Window.activeFocusItem?.parent === root)
            buttons.itemAt(selectedIndex)?.forceActiveFocus()
    }
    property bool animateSelection: false
    Repeater {
        id: buttons
        model: root.labels.length
        delegate: PanelButton {
            required property int index
            x: root.inset + index * root.stepWidth
            y: root.inset
            width: thumb.width; height: root.height - 2 * root.inset
            radius: thumb.radius
            opacity: 1
            tones: root.tones
            label: root.labels[index]
            labelColor: root.accented && Accessible.selected ? root.tones.accent : root.tones.ink
            fontSize: root.compact ? 11 : width < 85 ? 12 : 13
            labelOpacity: Accessible.selected ? 1 : 0.8
            activeFocusOnTab: activeFocus || (enabled && Accessible.selected)
            Accessible.name: root.accessibleLabels[index]
            Accessible.role: root.compact ? Accessible.RadioButton : Accessible.PageTab
            Accessible.checked: root.compact && Accessible.selected
            Accessible.selected: root.selectedIndex === index
            function move(step) {
                const next = buttons.itemAt((index + step + buttons.count) % buttons.count) as PanelButton
                next?.activated(false)
            }
            Keys.onLeftPressed: move(-1)
            Keys.onRightPressed: move(1)
            onActivated: byPointer => {
                if (Accessible.selected) return
                root.animateSelection = byPointer
                root.chosen(index, byPointer)
                root.animateSelection = false
            }
        }
    }
}

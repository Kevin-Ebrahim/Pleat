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
        x: slide.value
        y: (root.height - height) / 2
        width: root.stepWidth - (root.compact ? 2 : 0)
        height: root.compact ? 23 : 28
        radius: root.compact ? 6 : 8
        color: root.accented ? Qt.alpha(root.tones.accent, 0.20) : Qt.alpha(root.tones.ink, 0.105)
        ControlSlide {
            id: slide
            destination: root.inset + root.indicatorPosition * root.stepWidth
            motionEnabled: root.tones.motionEnabled
            shouldAnimate: () => !root.compact && root.animateSelection
        }
    }
    property bool animateSelection: false
    Repeater {
        id: buttons
        model: root.labels.length
        delegate: SegmentButton {
            group: buttons
            current: root.selectedIndex === index
            x: root.inset + index * root.stepWidth
            y: root.inset
            width: thumb.width; height: root.height - 2 * root.inset
            radius: thumb.radius
            opacity: 1
            tones: root.tones
            label: root.labels[index] ?? ""
            labelColor: root.accented && current ? root.tones.accent : root.tones.ink
            fontSize: root.compact ? 11 : width < 85 ? 12 : 13
            labelOpacity: current ? 1 : 0.8
            Accessible.name: root.accessibleLabels[index] ?? label
            Accessible.role: root.compact ? Accessible.RadioButton : Accessible.PageTab
            onActivated: byPointer => {
                if (current) return
                root.animateSelection = byPointer
                root.chosen(index, byPointer)
                root.animateSelection = false
            }
        }
    }
}

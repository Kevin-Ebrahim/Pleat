pragma ComponentBehavior: Bound
import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    required property string first
    required property string second
    required property bool selected
    signal chosen(bool value)
    height: 34
    color: Qt.alpha(tones.ink, 0.045)
    radius: 10

    Rectangle {
        id: thumb
        x: 3 + (root.selected ? width : 0); y: 3
        width: (parent.width - 6) / 2; height: 28
        radius: 8
        color: Qt.alpha(root.tones.ink, 0.105)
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
        model: 2
        delegate: PanelButton {
            required property int index
            x: 3 + index * width; y: 3
            width: thumb.width; height: 28
            tones: root.tones
            label: index === 0 ? root.first : root.second
            fontSize: width < 85 ? 12 : 13
            labelOpacity: Accessible.selected ? 1 : 0.8
            Accessible.role: Accessible.PageTab
            Accessible.selected: root.selected === (index === 1)
            onActivated: {
                if (Accessible.selected) return
                root.byPointer = pointerActivation
                root.chosen(index === 1)
            }
        }
    }
}

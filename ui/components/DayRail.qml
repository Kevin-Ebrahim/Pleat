pragma ComponentBehavior: Bound
import QtQuick
import ".."

Rectangle {
    id: rail
    required property var tones
    required property int startMinute
    required property int endMinute
    readonly property int until: endMinute < startMinute ? endMinute + 1440 : endMinute

    height: 4
    radius: height / 2
    color: Qt.alpha(tones.ink, 0.14)
    // Solar times can extend into either neighbouring day.
    Repeater {
        model: 3
        delegate: Rectangle {
            required property int index
            readonly property int shift: (index - 1) * 1440
            x: Math.max(0, rail.startMinute + shift) / 1440 * rail.width
            width: Math.max(0, Math.min(1440, rail.until + shift) / 1440 * rail.width - x)
            height: rail.height
            radius: rail.radius
            color: Qt.alpha(Style.warm, 0.56)
        }
    }
}

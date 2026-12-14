import QtQuick
import ".."

Rectangle {
    id: root
    required property var tones
    required property bool checked
    required property bool pressed
    width: 42; height: 24; radius: 12
    color: checked ? tones.accent : tones.muted
    opacity: !enabled ? 0.45 : pressed ? 0.75 : 1
    Rectangle {
        x: root.checked ? 21 : 3
        y: 3; width: 18; height: 18; radius: 9
        color: root.tones.paper
        Behavior on x {
            enabled: !Style.reduced
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
    }
}

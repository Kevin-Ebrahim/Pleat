import QtQuick
import ".."

Item {
    anchors.fill: parent

    // Observe keys before focused children consume them, without taking shortcuts.
    Keys.onShortcutOverride: event => {
        if (![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta].includes(event.key))
            FocusMode.keyboard = true
        event.accepted = false
    }

    // Observe presses before MouseAreas grab them. A passive grab leaves drags intact.
    Item {
        anchors.fill: parent
        z: 3
        PointHandler {
            acceptedButtons: Qt.AllButtons
            onActiveChanged: if (active) FocusMode.keyboard = false
        }
    }
}

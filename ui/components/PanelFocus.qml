import QtQuick

QtObject {
    required property Item panel
    property Item origin

    function enter(control, destination) {
        origin = control
        focus(destination)
    }
    function restore(byPointer = false) {
        focus(byPointer ? null : origin)
        origin = null
    }
    function focus(control) {
        if (control?.visible && control.enabled) control.forceActiveFocus()
        else panel.forceActiveFocus()
    }
}

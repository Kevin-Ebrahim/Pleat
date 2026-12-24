import QtQuick
import ".."

// Tab enters the selected segment. Arrows change the selection in place.
PanelButton {
    required property Repeater group
    required property int index
    required property bool current
    activeFocusOnTab: activeFocus || (enabled && current)
    Accessible.selected: current
    Accessible.role: Accessible.RadioButton
    Accessible.checkable: Accessible.role === Accessible.RadioButton
    Accessible.checked: Accessible.checkable && current

    // Follow pointer and provider changes only if focus was already in the group.
    onCurrentChanged: {
        if (current && parent && Window.activeFocusItem?.parent === parent) forceActiveFocus()
    }
    function move(step) {
        const next = group.itemAt((index + step + group.count) % group.count) as PanelButton
        next?.activated(false)
    }
    Keys.onLeftPressed: move(-1)
    Keys.onRightPressed: move(1)
}

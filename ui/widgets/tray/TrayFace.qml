pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Row {
    id: root
    required property StatusWidget slot
    required property TrayState tray
    readonly property TrayPanel panel: slot.page?.panel as TrayPanel
    readonly property var activePin: slot.popupOpen && tray.isPinned(panel?.selected) ? panel.selected : null
    readonly property bool highlighted: !!activePin
    readonly property real popupCenter: panel && panel.center >= 0 ? panel.center - slot.x : slot.iconCenter
    Connections {
        target: root.tray
        function onDismissRequested(pointer) { root.slot.page.host.dismiss(!pointer) }
    }
    Repeater {
        model: ScriptModel { values: root.tray.pinned }
        delegate: TrayButton {
            required property var modelData
            tray: root.tray
            entry: modelData
            inBar: true
            onMenuRequested: byPointer => {
                const slot = root.slot
                const opening = slot.page.host.open(slot, {native: true, immediate: !byPointer})
                if (opening === null) return
                root.tray.showMenu(entry, byPointer, slot.x + x + width / 2, opening)
            }
            menuOpen: root.activePin === entry
            hintsEnabled: !root.slot.popupOpen
            width: root.slot.cellWidth
            height: root.slot.height
        }
    }
}

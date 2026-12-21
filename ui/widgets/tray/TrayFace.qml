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
    // Keep the anchor in bar coordinates while pin changes reflow the widget.
    Connections {
        target: root.slot
        function onPopupOpenChanged() {
            if (root.slot.popupOpen && root.panel) root.panel.gridCenter = root.slot.x + root.slot.iconCenter
        }
    }
    Connections {
        target: root.tray
        function onDismissRequested(pointer) { root.slot.page.host.dismiss(!pointer) }
        function onMenuRequested(item, pointer, pinCenter) {
            const opening = root.slot.page.host.openNative(root.slot, pointer)
            const center = pinCenter < 0 ? root.slot.iconCenter : pinCenter
            root.tray.showMenu(item, pointer, root.slot.x + center, opening)
        }
    }
    Repeater {
        model: ScriptModel { values: root.tray.pinned }
        delegate: TrayButton {
            required property var modelData
            tray: root.tray
            entry: modelData
            inBar: true
            menuOpen: root.activePin === entry
            hintsEnabled: !root.slot.popupOpen
            width: root.slot.cellWidth
            height: root.slot.height
        }
    }
}

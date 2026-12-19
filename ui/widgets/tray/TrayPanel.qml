pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import "../.."

NavigablePanel {
    id: root
    required property var tray
    property SystemTrayItem selected: null
    tones: tray.tones
    contentHeight: selected ? menu.implicitHeight : grid.implicitHeight
    ListHover { id: hover }

    function showMenu(item) {
        navigate(true)
        selected = item
        menu.reset()
        forceActiveFocus()
    }
    function goBack(pointer) {
        navigate(pointer, false)
        if (menu.pop()) return
        const index = tray.items.indexOf(selected)
        selected = null
        if (!pointer && index >= 0) apps.itemAt(index)?.forceActiveFocus()
    }
    function handleEscape() {
        if (!selected) return false
        goBack(false)
        return true
    }
    Connections {
        target: root.tray
        function onItemsChanged() {
            if (!root.tray.items.includes(root.selected)) root.selected = null
        }
    }
    Grid {
        id: grid
        visible: !root.selected
        width: root.width
        columns: Math.max(1, Math.min(4, Math.floor(width / 60)))
        rowSpacing: 4
        opacity: root.progress
        x: root.slide
        Repeater {
            id: apps
            model: root.tray.items
            delegate: TrayButton {
                required property var modelData
                required property int index
                tray: root.tray
                entry: modelData
                width: grid.width / grid.columns
                height: 64
                showHover: hover.hoverEnabled
                onActiveFocusChanged: if (activeFocus) hover.keyboardNavigation = true
                KeyNavigation.left: apps.itemAt(index - 1)
                KeyNavigation.right: apps.itemAt(index + 1)
                KeyNavigation.up: apps.itemAt(index - grid.columns)
                KeyNavigation.down: apps.itemAt(index + grid.columns)
            }
        }
    }
    TrayMenu {
        id: menu
        visible: !!root.selected
        tray: root.tray
        entry: root.selected
        width: root.width
        opacity: root.progress
        x: root.slide
        onBack: pointer => root.goBack(pointer)
        onForward: pointer => root.navigate(pointer)
    }
}

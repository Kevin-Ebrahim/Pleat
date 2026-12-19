pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import "../.."

NavigablePanel {
    id: root
    required property var tray
    property SystemTrayItem selected: null
    tones: tray.tones
    property PopupPage islandPage: null
    readonly property real limit: islandPage && isFinite(islandPage.bodyLimit) ? islandPage.bodyLimit : 480
    contentHeight: selected ? menu.implicitHeight : grid.height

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
        if (!pointer && index >= 0) {
            grid.currentIndex = index
            grid.forceActiveFocus()
        }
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
    GridView {
        id: grid
        visible: !root.selected
        width: root.width
        height: Math.min(Math.max(cellHeight, root.limit), contentHeight)
        readonly property int columns: Math.max(1, Math.min(4, Math.floor(width / 60)))
        cellWidth: width / columns
        cellHeight: 68
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        PanelScroll on contentY { id: motion; widget: root.tray }
        ListHover { id: hover; scrollBehavior: motion }
        activeFocusOnTab: true
        onActiveFocusChanged: if (activeFocus) hover.keyboardNavigation = true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                currentIndex = event.key === Qt.Key_Home ? 0 : count - 1
                event.accepted = true
            }
        }
        opacity: root.progress
        x: root.slide
        model: SystemTray.items
        delegate: TrayButton {
            required property SystemTrayItem modelData
            tray: root.tray
            entry: modelData
            width: grid.cellWidth
            height: grid.cellHeight - 4
            showHover: hover.hoverEnabled
        }
    }
    TrayMenu {
        id: menu
        visible: !!root.selected
        tray: root.tray
        limit: root.limit
        entry: root.selected
        width: root.width
        opacity: root.progress
        x: root.slide
        onBack: pointer => root.goBack(pointer)
        onForward: pointer => root.navigate(pointer)
    }
}

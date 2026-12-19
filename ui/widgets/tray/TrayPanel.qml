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
    property real pinCenter: -1
    property real previousHeight: 0
    contentHeight: selected ? menu.measuredHeight || Math.max(menu.minimumHeight, previousHeight) : grid.height

    // Keep the previous height until the app supplies the new menu rows.
    function switchView(pointer, forward) {
        hover.keyboardNavigation = true
        previousHeight = enabled ? implicitHeight : 0
        animateLateResize = pointer
        navigate(pointer, forward)
    }

    function showMenu(item, pointer, center) {
        pinCenter = center
        switchView(pointer, true)
        selected = item
        menu.reset()
        forceActiveFocus()
    }
    function goBack(pointer) {
        switchView(pointer, false)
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
    onSelectedChanged: if (!selected) {
        animateLateResize = false
        pinCenter = -1
    }
    Connections {
        target: root.tray
        function onItemsChanged() {
            if (root.selected && !root.tray.items.includes(root.selected)) root.selected = null
        }
    }
    ListHover { id: hover; scrollBehavior: motion }
    GridView {
        id: grid
        visible: !root.selected
        width: cellWidth * Math.min(count, columns)
        height: Math.min(Math.max(cellHeight, root.limit), contentHeight)
        readonly property int columns: Math.max(1, Math.min(4, Math.floor(root.width / 60)))
        cellWidth: root.width / columns
        cellHeight: 64
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        PanelScroll on contentY { id: motion; widget: root.tray }
        activeFocusOnTab: true
        onActiveFocusChanged: if (activeFocus) hover.keyboardNavigation = true
        Keys.onPressed: event => {
            if ([Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Home, Qt.Key_End].includes(event.key))
                hover.keyboardNavigation = true
            if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                currentIndex = event.key === Qt.Key_Home ? 0 : count - 1
                event.accepted = true
            }
        }
        opacity: root.progress
        x: (root.width - width) / 2 + root.slide
        model: SystemTray.items
        delegate: TrayButton {
            required property SystemTrayItem modelData
            tray: root.tray
            entry: modelData
            width: grid.cellWidth
            height: grid.cellHeight
            showHover: hover.hoverEnabled
        }
    }
    TrayMenu {
        id: menu
        visible: !!root.selected
        tray: root.tray
        limit: root.limit
        hintsEnabled: hover.hoverEnabled
        entry: root.selected
        width: root.width
        opacity: root.progress
        x: root.slide
        onBack: pointer => root.goBack(pointer)
        onForward: pointer => root.switchView(pointer, true)
    }
}

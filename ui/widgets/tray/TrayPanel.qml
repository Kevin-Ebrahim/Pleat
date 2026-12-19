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
    readonly property int padding: 12
    readonly property int tileWidth: 76
    property int columns: 1
    readonly property real gridWidth: Math.min(columns * tileWidth + 2 * padding, tray.spec.popup.width ?? Infinity,
                                              islandPage?.host.maxWidth ?? Infinity)
    readonly property real menuWidth: Math.min(tray.spec.popup.width ?? Style.popupWidth, islandPage?.host.maxWidth ?? Infinity)
    readonly property real destinationWidth: selected ? menuWidth : gridWidth
    property real previousWidth: 0
    property real startProgress: 0
    readonly property real popupWidth: {
        if (Style.reduced || pinCenter >= 0 || progress === 1) return destinationWidth
        const fraction = (progress - startProgress) / (1 - startProgress)
        return previousWidth + (destinationWidth - previousWidth) * fraction
    }
    property real pinCenter: -1
    property real previousHeight: 0
    contentHeight: selected ? menu.measuredHeight || Math.max(menu.minimumHeight, previousHeight) : grid.height

    // Keep the previous height until the app supplies the new menu rows.
    function switchView(pointer, forward) {
        hover.keyboardNavigation = true
        const currentWidth = popupWidth
        previousHeight = enabled ? implicitHeight : 0
        animateLateResize = pointer
        navigate(pointer, forward)
        previousWidth = currentWidth
        startProgress = progress < 1 ? progress : 0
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
        const index = apps.indexOf(selected)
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
    // Keep the same columns and delegates under the pointer until the tray closes.
    ListModel {
        id: apps
        function indexOf(item) {
            for (let i = 0; i < count; ++i)
                if (get(i).entry === item) return i
            return -1
        }
        function sync(items) {
            for (let i = count - 1; i >= 0; --i)
                if (!items.includes(get(i).entry)) remove(i)
            for (const item of items)
                if (indexOf(item) < 0) insert(count, {entry: item})
        }
    }
    Component.onCompleted: {
        columns = Math.max(1, Math.min(4, tray.items.length))
        apps.sync(tray.items)
    }
    Connections {
        target: root.tray
        function onItemsChanged() {
            apps.sync(root.tray.items)
            if (root.selected && !root.tray.items.includes(root.selected)) root.selected = null
        }
    }
    ListHover { id: hover; scrollBehavior: motion }
    GridView {
        id: grid
        visible: !root.selected
        width: Math.max(1, root.gridWidth - 2 * root.padding)
        height: Math.min(Math.max(cellHeight, root.limit), contentHeight)
        readonly property int columns: Math.max(1, Math.min(root.columns, Math.floor(width / 60)))
        cellWidth: width / columns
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
        model: apps
        delegate: TrayButton {
            tray: root.tray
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
        width: Math.max(1, root.menuWidth - 2 * root.padding)
        opacity: root.progress
        x: (root.width - width) / 2 + root.slide
        onBack: pointer => root.goBack(pointer)
        onForward: pointer => root.switchView(pointer, true)
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import Quickshell.Wayland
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
    readonly property real surfaceWidth: {
        if (Style.reduced || progress === 1) return destinationWidth
        const fraction = (progress - startProgress) / (1 - startProgress)
        return previousWidth + (destinationWidth - previousWidth) * fraction
    }
    // Begin the fade only when the controls fit inside the surface.
    readonly property real reveal: {
        const remaining = (destinationWidth - surfaceWidth) / 2
        return Math.min(progress, Math.max(0, 1 - remaining / padding))
    }
    property real gridCenter: -1
    property real pinCenter: -1
    readonly property real center: pinCenter >= 0 ? pinCenter : gridCenter
    property real previousHeight: 0
    contentHeight: selected ? menu.measuredHeight || Math.max(menu.minimumHeight, previousHeight) : grid.height

    // Tray commands don't say whether they open a window. Keep the menu
    // usable until focus moves to an app or the selected tray item exits.
    property bool actionTaken: false
    onEnabledChanged: if (!enabled) actionTaken = false
    Connections {
        target: ToplevelManager
        enabled: root.actionTaken
        function onActiveToplevelChanged() {
            if (ToplevelManager.activeToplevel) root.tray.dismissRequested(false)
        }
    }

    // Keep the previous height until the app supplies the new menu rows.
    function switchView(pointer, forward) {
        actionTaken = false
        hover.keyboardNavigation = true
        const currentWidth = surfaceWidth
        previousHeight = enabled ? implicitHeight : 0
        animateLateResize = pointer
        navigate(pointer, forward)
        previousWidth = currentWidth
        startProgress = progress < 1 ? progress : 0
    }

    function showMenu(item, pointer, center, opening) {
        if (!opening && selected === item && !menu.path.length) return
        pinCenter = center
        switchView(pointer, true)
        if (opening) previousWidth = menuWidth
        selected = item
        menu.reset()
        menu.forceActiveFocus()
    }
    function goBack(pointer) {
        switchView(pointer, false)
        if (menu.pop(pointer)) return
        const index = slots.indexOf(selected)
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
        // The app has already removed its menu. Don't flash the grid on exit.
        if (actionTaken) tray.dismissRequested(false)
        animateLateResize = false
        pinCenter = -1
    }
    // Leave gaps until close so neither exits nor registrations replace a target under the pointer.
    ListModel {
        id: slots
        function indexOf(item) {
            for (let i = 0; i < count; ++i)
                if (!get(i).vacant && get(i).app === item) return i
            return -1
        }
        function sync(items) {
            for (let i = 0; i < count; ++i)
                if (!get(i).vacant && !items.includes(get(i).app)) setProperty(i, "vacant", true)
            for (const item of items)
                if (indexOf(item) < 0) insert(count, {app: item, vacant: false})
            if (grid.currentIndex < 0 || get(grid.currentIndex).vacant) grid.seek(0, 1)
        }
    }
    Component.onCompleted: {
        columns = Math.max(1, Math.min(4, tray.items.length))
        slots.sync(tray.items)
    }
    Connections {
        target: root.tray
        function onItemsChanged() {
            slots.sync(root.tray.items)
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
        function seek(start, step) {
            for (let i = start; i >= 0 && i < count; i += step) {
                if (slots.get(i).vacant) continue
                currentIndex = i
                return
            }
        }
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Home: seek(0, 1); break
            case Qt.Key_End: seek(count - 1, -1); break
            case Qt.Key_Left: seek(currentIndex - 1, -1); break
            case Qt.Key_Right: seek(currentIndex + 1, 1); break
            case Qt.Key_Up: seek(currentIndex - columns, -columns); break
            case Qt.Key_Down: seek(currentIndex + columns, columns); break
            default: return
            }
            hover.keyboardNavigation = true
            event.accepted = true
        }
        opacity: root.reveal
        enabled: opacity > 0
        x: (root.width - width) / 2 + root.slide
        model: slots
        delegate: TrayButton {
            required property SystemTrayItem app
            required property bool vacant
            entry: vacant ? null : app
            visible: !!entry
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
        opacity: root.reveal
        enabled: opacity > 0
        x: (root.width - width) / 2 + root.slide
        onBack: pointer => root.goBack(pointer)
        onForward: pointer => root.switchView(pointer, true)
        onInvoked: root.actionTaken = true
    }
}

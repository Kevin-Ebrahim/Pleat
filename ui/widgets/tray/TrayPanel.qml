pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import "../.."

NavigablePanel {
    id: root
    required property var tray
    property TrayMenu menu: null
    readonly property SystemTrayItem selected: menu?.entry ?? null
    property Item outgoing: null
    tones: tray.tones
    backDuration: Style.dismissMs
    property PopupPage islandPage: null
    readonly property QtObject presentation: QtObject {
        readonly property real preferredWidth: root.destinationWidth
        readonly property real surfaceWidth: root.surfaceWidth
        readonly property int inset: root.padding
        readonly property bool headerless: true
        // The host clips the outgoing menu while the grid has its narrower layout.
        readonly property bool clipContent: !root.outgoing || Style.reduced
    }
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
    // Capture once per presentation or anchor change. Pinning can reflow the bar.
    readonly property StatusWidget gridAnchor: islandPage?.presented ? islandPage.host.anchor : null
    property real gridCenter: -1
    onGridAnchorChanged: if (gridAnchor) gridCenter = gridAnchor.x + gridAnchor.iconCenter
    property real previousCenter: -1
    property real pinCenter: -1
    readonly property real destinationCenter: selected && pinCenter >= 0 ? pinCenter : gridCenter
    readonly property real fraction: (progress - startProgress) / (1 - startProgress)
    readonly property real travel: Style.reduced ? 1 : fraction
    readonly property bool shrinking: previousWidth > destinationWidth
    // Fade wide rows before the surface can crop their ends on the way back.
    readonly property real widthProgress: shrinking ? Math.max(0, 2 * travel - 1) : travel
    readonly property real center: previousCenter + (destinationCenter - previousCenter) * travel
    readonly property real surfaceWidth: previousWidth + (destinationWidth - previousWidth) * widthProgress

    // Keep the old view painted until the incoming controls fit.
    readonly property real reveal: shrinking ? (Style.reduced ? 1 : Math.min(1, 2 * fraction))
        : Math.min(fraction, Math.max(0, 1 - (destinationWidth - surfaceWidth) / (2 * padding)))
    function blend(view) {
        if (outgoing === view) return 1 - reveal
        if (view !== (selected ? menu : grid)) return 0
        return outgoing ? reveal : 1
    }
    function releaseOutgoing() {
        if (progress !== 1) return
        outgoing = null
        // A second switch can interrupt Back before its menu has been released.
        for (const view of [first, second]) {
            if (view !== menu && view.entry) {
                view.reset()
                view.entry = null
            }
        }
    }
    onProgressChanged: if (progress === 1) Qt.callLater(releaseOutgoing)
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
        const currentCenter = center
        previousHeight = enabled ? implicitHeight : 0
        animateLateResize = pointer
        navigate(pointer, forward)
        previousCenter = currentCenter
        previousWidth = currentWidth
        startProgress = progress < 1 ? progress : 0
    }

    function showMenu(item, pointer, anchor = -1, opening = false) {
        if (!opening && selected === item) {
            pinCenter = anchor
            if (menu.path.length) {
                switchView(pointer, false)
                menu.reset()
                menu.forceActiveFocus()
            }
            return
        }
        const next = menu === first ? second : first
        switchView(pointer && !opening, true)
        outgoing = opening ? null : menu ?? grid
        pinCenter = anchor
        next.reset()
        next.entry = item
        menu = next
        menu.forceActiveFocus()
        releaseOutgoing()
    }
    function goBack(pointer) {
        switchView(pointer, false)
        if (menu.pop(pointer)) return
        const index = slots.indexOf(selected)
        outgoing = menu
        menu = null
        releaseOutgoing()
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
        function onShowMenu(item, pointer, anchor, opening) {
            if (root.islandPage?.presented) root.showMenu(item, pointer, anchor, opening)
        }
        function onItemsChanged() {
            slots.sync(root.tray.items)
            if (root.selected && !root.tray.items.includes(root.selected)) root.menu = null
        }
    }
    ListHover { id: hover; scrollBehavior: motion }
    GridView {
        id: grid
        visible: opacity > 0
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
        opacity: root.blend(grid)
        enabled: !root.selected && opacity > 0
        x: (root.width - width) / 2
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
            onMenuRequested: byPointer => root.showMenu(entry, byPointer)
        }
    }
    // Alternate menu instances so a pin switch never replaces live rows mid-fade.
    component AppMenu: TrayMenu {
        id: view
        visible: !!entry && opacity > 0
        tray: root.tray
        limit: root.limit
        viewportHeight: root.implicitHeight
        hintsEnabled: enabled && hover.hoverEnabled
        entry: null
        width: Math.max(1, root.menuWidth - 2 * root.padding)
        // Swap the heading once. Only the action lists crossfade between apps.
        readonly property bool switchingApps: !!root.selected && root.outgoing instanceof TrayMenu
        opacity: switchingApps ? 1 : root.blend(view)
        showHeading: !switchingApps || root.menu === view
        actionsOpacity: switchingApps ? root.blend(view) : 1
        enabled: root.menu === view && opacity > 0
        x: (root.width - width) / 2
        onBack: pointer => root.goBack(pointer)
        onForward: pointer => root.switchView(pointer, true)
        onInvoked: root.actionTaken = true
    }
    AppMenu { id: first }
    AppMenu { id: second }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import "../.."

WidgetState {
    id: root
    readonly property var items: SystemTray.items.values
    readonly property WidgetStore store: WidgetStore { spec: root.spec }
    property var pins: []
    Component.onCompleted: {
        const saved = store.load([])
        if (Array.isArray(saved)) pins = saved.filter(id => typeof id === "string" && id)
    }

    // Keep the pin when an app exits. A second instance can share the same ID.
    function key(item) { return item?.id || item?.title || "" }
    function isPinned(item) { return pins.includes(key(item)) }
    function togglePin(item) {
        const id = key(item)
        if (!id) return
        pins = isPinned(item) ? pins.filter(value => value !== id) : [...pins, id]
        store.save(pins)
    }
    readonly property var pinned: items.filter(isPinned).sort((a, b) =>
        pins.indexOf(key(a)) - pins.indexOf(key(b)))
    readonly property bool attention: items.some(item => !isPinned(item) && item.status === Status.NeedsAttention)
    available: items.length > 0
    active: attention
    data: ({count: items.length, pinned: pinned.length, attention})
    panel: Component { TrayPanel { tray: root } }

    signal menuRequested(var item)
    signal dismissRequested()
    function activate(item, button) {
        if (!item) return
        if (button === Qt.RightButton || (button === Qt.LeftButton && item.onlyMenu)) {
            menuRequested(item)
            return
        }
        if (button === Qt.MiddleButton) item.secondaryActivate()
        else item.activate()
        dismissRequested()
    }
}

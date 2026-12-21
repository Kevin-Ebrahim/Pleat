pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import "../.."
import "TrayText.js" as TrayText

WidgetState {
    id: root
    attentionText: "needs attention"
    readonly property var items: SystemTray.items.values
    readonly property WidgetStore store: WidgetStore { spec: root.spec }
    property var pins: []
    Component.onCompleted: {
        const saved = store.load([])
        if (Array.isArray(saved)) pins = saved.filter(pin => typeof pin === "string" ? !!pin
            : typeof pin?.id === "string" && typeof pin.title === "string" && Number.isInteger(pin.index))
    }

    function key(item) { return TrayText.line(item?.id) || TrayText.title(item) }

    // Single-instance apps can change their title freely. When an ID is
    // shared, distinguish accounts by title, then by registration order.
    function account(item) {
        const id = key(item)
        const title = TrayText.title(item)
        const instances = items.filter(other => key(other) === id && TrayText.title(other) === title)
        return {id, title, index: instances.indexOf(item)}
    }
    function resolve(pin) {
        if (typeof pin === "string") return items.find(item => key(item) === pin)
        return items.filter(item => key(item) === pin.id && TrayText.title(item) === pin.title)[pin.index]
    }
    readonly property var matches: pins.map(resolve)
    readonly property var pinned: matches.filter(item => !!item)
    function isPinned(item) { return !!item && pinned.includes(item) }
    // An ID pinned before the second account launches must stay with
    // its original owner if that account subsequently exits.
    onItemsChanged: {
        if (!pins?.length) return
        const qualified = pins.map(pin => {
            if (typeof pin !== "string") return pin
            const owners = items.filter(item => key(item) === pin)
            return owners.length > 1 ? account(owners[0]) : pin
        })
        if (qualified.some((pin, i) => pin !== pins[i])) {
            pins = qualified
            store.save(pins)
        }
    }
    function togglePin(item) {
        const id = key(item)
        if (!id) return
        const index = matches.indexOf(item)
        if (index >= 0) pins = pins.filter((_, i) => i !== index)
        else {
            const shared = items.some(other => other !== item && key(other) === id)
                || pins.some(pin => pin.id === id)
            pins = [...pins, shared ? account(item) : id]
        }
        store.save(pins)
    }
    attention: items.some(item => !isPinned(item) && item.status === Status.NeedsAttention)
    available: items.length > 0
    active: attention
    data: ({count: items.length, pinned: pinned.length, attention})
    panel: Component { TrayPanel { tray: root } }

    signal menuRequested(var item, bool pointer, real pinCenter)
    signal showMenu(var item, bool pointer, real anchor, bool opening)
    signal dismissRequested(bool pointer)
    function activate(item, button, pointer, pinCenter) {
        if (!item) return
        if (button === Qt.RightButton || (button === Qt.LeftButton && item.onlyMenu)) {
            menuRequested(item, pointer, pinCenter)
            return
        }
        if (button === Qt.MiddleButton) item.secondaryActivate()
        else item.activate()
        dismissRequested(pointer)
    }
}

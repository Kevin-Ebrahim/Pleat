pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    property WidgetStore store: WidgetStore { spec: root.spec }
    readonly property string defaults: JSON.stringify(spec.cities ?? [])
    property var session: ({cities: [], home: ""})
    property bool twelveHour: false
    readonly property var catalog: TimeZones.catalog
    readonly property string local: catalog?.local ?? ""
    readonly property var cities: catalog?.cities ?? ({})
    readonly property string home: session.cities.includes(session.home) && cities[session.home] ? session.home : local
    readonly property int pendingRows: session.cities.length + Number(!session.cities.includes(spec.local_zone))
    readonly property int firstMovable: home === local ? 1 : 2
    readonly property var order: {
        if (!cities[home] || !cities[local]) return []
        const pinned = home === local ? [home] : [home, local]
        return pinned.concat(session.cities.filter(id => cities[id] && !pinned.includes(id)))
    }

    property Timer undoTimer: Timer {
        id: removal
        property var previous
        interval: 5000
    }
    readonly property bool canUndo: removal.running

    function restore() {
        removal.stop()
        const saved = store.load(null)
        session = saved?.defaults === defaults ? saved : {cities: spec.cities ?? [], home: ""}
    }
    Component.onCompleted: restore()
    onDefaultsChanged: if (store && undoTimer) restore()

    function update(cities, home = session.home) {
        removal.stop()
        session = {defaults, cities, home}
        store.save(session)
    }
    function add(id) {
        if (cities[id] && id !== local && !session.cities.includes(id)) update([...session.cities, id])
    }
    function remove(id) {
        if (id === local || !session.cities.includes(id)) return
        removal.previous = session
        update(session.cities.filter(zone => zone !== id), home === id ? "" : session.home)
        removal.restart()
    }
    function undo() {
        if (canUndo) update(removal.previous.cities, removal.previous.home)
    }
    function pin(id) {
        if (order.includes(id)) update(session.cities, id === local ? "" : id)
    }
    function move(from, to) {
        if (from === to || Math.min(from, to) < firstMovable || Math.max(from, to) >= order.length) return false
        const ids = session.cities.slice()
        const target = ids.indexOf(order[to])
        const source = ids.indexOf(order[from])
        ids.splice(target, 0, ids.splice(source, 1)[0])
        update(ids)
        return true
    }

    panel: Component { WorldClockPanel { world: root } }
}

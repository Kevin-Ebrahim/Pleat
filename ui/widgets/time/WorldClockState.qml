pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    property TimeStore store: TimeStore { spec: root.spec }
    readonly property string defaults: JSON.stringify(spec.cities ?? [])
    property var cities: []
    property string home: ""
    property bool twelveHour: false
    function restore() {
        const saved = store.load(null)
        home = saved?.defaults === defaults ? saved.home ?? "" : ""
        cities = saved?.defaults === defaults ? saved.cities : spec.cities ?? []
    }
    Component.onCompleted: restore()
    onDefaultsChanged: if (store) restore()
    function update(zones, base = home) {
        home = base
        cities = zones
        store.save({defaults, cities, home})
    }
    panel: Component { WorldClockPanel { world: root } }
}

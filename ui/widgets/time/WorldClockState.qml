pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    property TimeStore store: TimeStore { spec: root.spec }
    readonly property string defaults: JSON.stringify(spec.cities ?? [])
    property var cities: []
    function restore() {
        const saved = store.load(null)
        cities = saved?.defaults === defaults ? saved.cities : spec.cities ?? []
    }
    Component.onCompleted: restore()
    onDefaultsChanged: if (store) restore()
    function update(zones) {
        cities = zones
        store.save({defaults, cities})
    }
    panel: Component { WorldClockPanel { world: root } }
}

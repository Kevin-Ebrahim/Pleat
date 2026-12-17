pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import "../.."

QtObject {
    id: root
    required property var spec
    readonly property Settings store: Settings {
        location: StatePath.location(root.spec.source, root.spec.id)
    }

    function load(fallback) {
        try {
            return JSON.parse(store.value("session", "null")) ?? fallback
        } catch (error) {
            return fallback
        }
    }

    function save(session) {
        store.setValue("session", JSON.stringify(session))
        store.sync()
    }
}

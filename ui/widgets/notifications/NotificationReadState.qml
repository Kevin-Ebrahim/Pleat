pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell

QtObject {
    id: root
    required property string widgetId
    property Settings store: Settings {
        location: "file:" + Quickshell.statePath("notifications-" + root.widgetId + ".ini")
    }
    property double through: 0
    property var keys: []
    Component.onCompleted: {
        try {
            const saved = JSON.parse(store.value("seen", "null"))
            if (saved && Number.isFinite(saved.time) && Array.isArray(saved.keys)) {
                through = saved.time
                keys = saved.keys
            }
        } catch (error) {}
    }

    function isNew(item) {
        return item.time > through || (item.time === through && !keys.includes(item.key))
    }

    function seen(items) {
        if (!items.length || items[0].time < through) return
        // Distinct messages can share the newest timestamp.
        const newest = items[0].time
        const ids = new Set(newest === through ? keys : [])
        for (const item of items) {
            if (item.time === newest) ids.add(item.key)
        }
        if (through === newest && keys.length === ids.size) return
        through = newest
        keys = Array.from(ids)
        store.setValue("seen", JSON.stringify({time: through, keys: keys}))
        store.sync()
    }
}

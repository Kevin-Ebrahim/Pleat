pragma ComponentBehavior: Bound
import QtQuick
import ".."

CommandState {
    id: root
    readonly property var activity: spec.activity ?? ({})
    // The provider lives for the widget's lifetime, including while another
    // activity occupies its slot. Only its views come and go.
    readonly property Loader backend: Loader {
        readonly property string path: root.activity.qml ?? ""
        onStatusChanged: if (status === Loader.Error) LiveConfig.componentStatus(path, status)
        onPathChanged: if (path) setSource(path, {widget: root})
        onLoaded: {
            LiveConfig.componentStatus(path, Loader.Ready)
            if (typeof root.custom?.active !== "boolean")
                console.warn(root.spec.id, "activity needs a boolean active property")
        }
    }
    readonly property var custom: backend.item
    active: activity.qml ? custom?.active === true : data.enabled === true
    available: !activity.qml || typeof custom?.active === "boolean"
    activityText: {
        const value = activity.qml ? custom?.text : activity.field ? data[activity.field] : null
        if (typeof value !== "string" && !Number.isFinite(value)) return ""
        const text = String(value).replace(/\s+/g, " ").trim()
        return text ? text + (activity.unit ?? "") : ""
    }
    activityIndicator: custom?.indicator ?? null
    panel: custom?.panel ?? standard
    compactPanel: custom?.panel ?? (spec.popup?.qml ? null : standard)
    readonly property Component standard: Component { ControlPanel { widget: root } }

    activityShortcut: ActivityShortcut {
        opensPanel: !root.activity.shortcut
        label: root.activity.shortcut ?? "Open " + root.title
        text: root.activity.shortcut ?? "Open"
        icon: opensPanel ? "󰅀" : root.icon
        fallback: opensPanel ? "⌄" : root.fallback
        enabled: opensPanel || (root.active && !root.failed && !root.writing && !root.pending && !root.requested
            && (!root.activity.qml || typeof root.custom?.trigger === "function"))
        onActivated: root.trigger()
    }
    onTrigger: if (activity.qml) custom?.trigger?.()

    property bool wasActive: false
    onFailedChanged: if (failed) wasActive = false
    onObserved: {
        if (wasActive && !active && activity.completion) activityCompleted(activity.completion)
        wasActive = active
    }
}

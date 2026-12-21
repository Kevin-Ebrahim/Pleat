pragma ComponentBehavior: Bound
import QtQuick
import ".."

CommandState {
    id: root
    readonly property var activity: spec.activity ?? ({})
    // The provider lives for the widget's lifetime, including while another
    // activity occupies its slot. Only its views come and go.
    readonly property WidgetLoader backend: WidgetLoader {
        path: root.activity.qml ?? ""
        role: "activity"
        widget: root
    }
    readonly property var custom: backend.content
    readonly property bool hasTrigger: typeof custom?.trigger === "function"
    readonly property bool hasActive: typeof custom?.active === "boolean"
    readonly property string shortcut: activity.shortcut ?? ""
    onCustomChanged: Qt.callLater(checkInterface)
    onShortcutChanged: Qt.callLater(checkInterface)

    function checkInterface() {
        if (!custom) return
        const reason = !hasActive ? "activity needs a boolean active property"
            : shortcut && !hasTrigger ? "activity shortcut " + shortcut + " needs a trigger() function" : ""
        if (LiveConfig.preview)
            LiveConfig.feedback.component("activity", backend.path, !reason, reason)
        else if (reason) console.warn(spec.id, reason)
    }

    active: activity.qml ? custom?.active === true : data.enabled === true
    available: !activity.qml || hasActive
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
            && (!root.activity.qml || root.hasTrigger))
        onActivated: root.trigger()
    }
    onActionRequested: if (activity.qml) custom?.trigger?.()

    property bool wasActive: false
    onFailedChanged: if (failed) wasActive = false
    onObserved: {
        if (wasActive && !active && activity.completion) activityCompleted(activity.completion)
        wasActive = active
    }
}

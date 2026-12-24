pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import "../.."

WidgetState {
    id: root
    labelSample: "100%"
    rightActionEnabled: shortcut
    readonly property var metrics: spec.metrics
    property string selected: ""
    property var modes: ({})
    property bool shortcut: true
    property bool settingsOpen: false
    property Settings prefs: Settings {
        location: StatePath.location("resources", root.spec.id)
    }
    readonly property var groups: {
        const shared = metrics.filter(key => !modes[key])
        return metrics.filter(key => modes[key] === 1 || key === shared[0])
            .map(key => modes[key] === 1 ? [key] : shared)
    }
    readonly property var members: groups.find(keys => keys.includes(selected)) ?? groups[0] ?? []
    readonly property string metric: members.includes(selected) ? selected : members[0] ?? ""
    readonly property var reading: ResourceFeed.sample[metric] ?? ({})
    readonly property bool combined: members.length > 1
    readonly property string heading: members.length === 3 || (metrics.length === 1 && spec.id !== "resources") ? title : members.join(" + ").toUpperCase()
    readonly property bool canLaunch: !spec.monitor_missing
    readonly property string monitorName: spec.monitor[spec.monitor.length - 1].split("/").pop()
    readonly property var barColors: metricColors(spec.active_color ?? Style.accent)
    readonly property var colors: {
        if (metrics.length === 1 && (spec.popup?.accent || spec.active_color))
            return {[metric]: tones.accent}
        return metricColors(tones.accent)
    }
    iconColor: barColors[metric]

    function metricColors(cpu) {
        const ram = Style.seriesColor(Style.warm, [cpu])
        const gpu = Style.seriesColor(Style.palette.orange, [cpu, ram])
        return {cpu, ram, gpu}
    }

    function symbolFor(key) {
        return ({cpu: "", ram: "", gpu: "󰢮"})[key] ?? ""
    }
    function percentage(key) {
        const value = ResourceFeed.sample[key]?.percent
        return Number.isFinite(value) ? value + "%" : "—"
    }
    function restore() {
        const saved = prefs.value("placements", "")
        let next = {}
        if (saved.length === metrics.length && /^[012]+$/.test(saved) && /[01]/.test(saved)
                && prefs.value("metrics", "") === metrics.join("-"))
            metrics.forEach((key, i) => next[key] = Number(saved[i]))
        modes = next
        shortcut = String(prefs.value("shortcut", true)) === "true"
    }
    function save() {
        prefs.setValue("metrics", metrics.join("-"))
        prefs.setValue("placements", metrics.map(k => modes[k] ?? 0).join(""))
        prefs.setValue("shortcut", shortcut)
        prefs.sync()
        ResourceFeed.preferencesChanged(spec.id)
    }
    function place(key, mode) {
        if (mode === 2 && metrics.every(k => key === k || modes[k] === 2)) return
        modes = Object.assign({}, modes, {[key]: mode})
        selected = metric
        save()
    }
    Component.onCompleted: restore()
    property Connections changed: Connections {
        target: ResourceFeed
        function onPreferencesChanged(widgetId) {
            if (widgetId === root.spec.id) root.restore()
        }
    }
    symbol: symbolFor(metric)
    suffix: combined ? "" : percentage(metric)
    data: {
        const result = {groups, metric, percent: reading.percent ?? null, shortcut}
        for (const key of metrics) result[key] = ResourceFeed.sample[key] ?? null
        return result
    }
    function launch() {
        if (canLaunch) Quickshell.execDetached(spec.monitor)
    }
    onActionRequested: launch()
    panel: Component { ResourcePanel { source: root } }
}

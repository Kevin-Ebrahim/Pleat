pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

WidgetState {
    id: root
    readonly property string executable: Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat"
    readonly property WidgetStore store: WidgetStore { spec: root.spec }
    readonly property string defaults: JSON.stringify(spec.location ?? null)
    readonly property var configured: spec.location ? {id: 0, name: title, latitude: spec.location.latitude,
        longitude: spec.location.longitude} : null
    property var recent: []
    property bool useDefault: true
    readonly property var location: useDefault ? configured : recent[0]
    readonly property var choices: !configured ? recent : useDefault ? [configured, ...recent] : [...recent, configured]

    function selectCity(city) {
        if (city.id === location?.id) return
        forecast = null
        failed = false
        notifiedUntil = 0
        useDefault = city.id === 0
        if (!useDefault) recent = [city, ...recent.filter(c => c.id !== city.id)].slice(0, 5)
        store.save({defaults, recent, useDefault})
        if (loading) fetch.running = false
        else updateForecast()
    }

    property var forecast: null
    readonly property var current: forecast?.days[0].hours[0] ?? null
    readonly property bool loading: fetch.running
    readonly property bool stale: !!current && (failed || minute * 60 - current.time > 1800)
    readonly property bool rainSoon: !!forecast?.rain_at && !stale && forecast.rain_at > minute * 60
    property double notifiedUntil: 0
    signal rainExpected()
    symbol: current ? condition(current.code, current.daylight).icon : "󰖐"
    suffix: current ? current.temperature + "°" : "–°"
    data: ({temperature: current?.temperature, code: current?.code, rainSoon, stale})
    panel: Component { WeatherPanel { weather: root } }

    function condition(code, day = true) {
        if (code === 0) return day ? {icon:"󰖙", label:"Sunny"} : {icon:"󰖔", label:"Clear"}
        if (code <= 2) return {icon:day ? "󰖕" : "󰼱", label:"Partly cloudy"}
        if (code === 3) return {icon:"󰖐", label:"Overcast"}
        if (code <= 48) return {icon:"󰖑", label:"Fog"}
        if (code >= 95) return {icon:"󰖓", label:"Thunderstorms"}
        if (code >= 85 || (code >= 71 && code <= 77)) return {icon:"󰖘", label:"Snow"}
        if ([56,57,66,67].includes(code)) return {icon:"󰙿", label:"Freezing rain"}
        return {icon:"󰖗", label:code < 60 ? "Drizzle" : code >= 80 ? "Showers" : "Rain"}
    }

    property SystemClock clock: SystemClock { precision: SystemClock.Minutes }
    readonly property double minute: Math.floor(clock.date.getTime() / 60000)
    property double requested: 0
    onMinuteChanged: if (requested) refresh()
    Component.onCompleted: {
        const saved = store.load(null)
        if (saved?.defaults === defaults && Array.isArray(saved.recent) && saved.recent.length) {
            recent = saved.recent
            useDefault = saved.useDefault
        }
        refresh()
    }
    onRefresh: if (!requested || Math.abs(minute - requested) >= 10) updateForecast()
    function updateForecast() {
        if (!location || loading) return
        requested = minute
        fetch.cityId = location.id
        fetch.exec([executable,
            "weather-forecast", String(location.latitude), String(location.longitude)])
    }
    property Process request: Process {
        id: fetch
        property double cityId: 0
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (cityId !== root.location?.id) {
                Qt.callLater(root.updateForecast)
                return
            }
            let result
            try { result = code === 0 ? JSON.parse(output.text) : null }
            catch (error) { result = null }
            root.failed = !Array.isArray(result?.days) || result.days.length !== 7
                || !result.days.every(day => Array.isArray(day?.hours) && day.hours.length > 0)
            if (root.failed) return
            root.forecast = result
            if (root.rainSoon && Date.now() >= root.notifiedUntil) {
                root.notifiedUntil = Date.now() + 3600000
                root.rainExpected()
            }
        }
    }
}

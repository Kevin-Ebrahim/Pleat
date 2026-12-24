pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../.."

WidgetState {
    id: root
    labelSample: "-88°"
    readonly property string executable: Quickshell.env("PLEAT_EXECUTABLE") || Quickshell.shellDir + "/../pleat"
    readonly property WidgetStore store: WidgetStore { spec: root.spec }
    readonly property string defaults: JSON.stringify(spec.location ?? null)
    readonly property var configured: spec.location ? {id: 0, name: title, latitude: spec.location.latitude,
        longitude: spec.location.longitude} : null
    property var recent: []
    property bool useDefault: true
    readonly property var location: useDefault ? configured : recent[0]
    readonly property var choices: !configured ? recent : useDefault ? [configured, ...recent] : [...recent, configured]

    // Retain the current city and recent cities in memory. Only the last
    // selection needs a forecast on disk for the next shell startup.
    readonly property int refreshMinutes: 10
    readonly property string locationKey: location ? location.latitude + "," + location.longitude : ""
    property var forecasts: []
    property var searches: []

    function valid(result) {
        return Array.isArray(result?.days) && result.days.length === 7
            && result.days.every(day => Array.isArray(day?.hours) && day.hours.length > 0
                && day.hours.every(h => Number.isFinite(h?.time) && Number.isFinite(h.temperature)))
    }

    function restoreForecast() {
        const entry = forecasts.find(item => item.key === locationKey)
        requested = entry?.minute ?? 0
        notifiedUntil = entry?.notifiedUntil ?? 0
        const age = minute - requested
        forecast = age >= 0 && age < refreshMinutes && valid(entry?.forecast) ? entry.forecast : null
        if (!forecast) requested = 0
    }

    function rememberForecast() {
        const entry = {key: locationKey, minute: requested, notifiedUntil, forecast}
        forecasts = [entry, ...forecasts.filter(item => item.key !== locationKey)].slice(0, 6)
        store.store.setValue("forecast", JSON.stringify(entry))
    }

    function selectCity(city) {
        if (city.id === location?.id) return
        useDefault = city.id === 0
        if (!useDefault) recent = [city, ...recent.filter(c => c.id !== city.id)].slice(0, 5)
        changeLocation()
    }

    function removeCity(id) {
        const city = recent.find(c => c.id === id)
        if (!city) return
        const active = location?.id === id
        if (active) useDefault = !!configured
        recent = recent.filter(c => c.id !== id)
        const key = city.latitude + "," + city.longitude
        if (locationKey !== key) forecasts = forecasts.filter(item => item.key !== key)
        if (active) changeLocation()
        else store.save({defaults, recent, useDefault})
    }

    function changeLocation() {
        failed = false
        restoreForecast()
        if (forecast) rememberForecast()
        else store.store.setValue("forecast", "null")
        store.save({defaults, recent, useDefault})
        if (loading) fetch.running = false
        else if (!forecast) updateForecast()
    }

    property var forecast: null
    readonly property var current: forecast?.days[0].hours[0] ?? null
    readonly property bool loading: fetch.running
    readonly property bool stale: !!current && (failed || minute * 60 - current.time > 1800)
    readonly property bool rainSoon: !!forecast?.rain_at && !stale && forecast.rain_at > minute * 60
    property double notifiedUntil: 0
    alertActive: rainSoon
    readonly property var sky: current ? condition(current.code, current.daylight) : null
    symbol: sky?.icon ?? "󰖐"
    iconColor: stale ? Style.muted : sky?.tint ?? null
    completionColor: spec.active_color ?? Style.cool
    suffix: current ? current.temperature + "°" : "–°"
    data: ({temperature: current?.temperature, code: current?.code, rainSoon, stale})
    panel: Component { WeatherPanel { weather: root } }

    function condition(code, day = true, tones = Style) {
        if (code === 0) return day ? {icon:"󰖙", label:"Sunny", tint:Style.warm} : {icon:"󰖔", label:"Clear", tint:Style.cool}
        if (code <= 2) return {icon:day ? "󰖕" : "󰼱", label:"Partly cloudy", tint:day ? Style.warm : Style.cool}
        if (code === 3) return {icon:"󰖐", label:"Overcast", tint:tones.muted}
        if (code <= 48) return {icon:"󰖑", label:"Fog", tint:tones.muted}
        if (code >= 95) return {icon:"󰖓", label:"Thunderstorms", tint:Style.palette.magenta}
        if (code >= 85 || (code >= 71 && code <= 77)) return {icon:"󰖘", label:"Snow", tint:Style.palette.cyan}
        if ([56,57,66,67].includes(code)) return {icon:"󰙿", label:"Freezing rain", tint:Style.cool}
        return {icon:"󰖗", tint:Style.cool, label:code < 60 ? "Drizzle" : code >= 80 ? "Showers" : "Rain"}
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
        if (location) {
            try {
                const cached = JSON.parse(store.store.value("forecast", "null"))
                if (cached?.key === locationKey) forecasts = [cached]
            } catch (error) {}
            restoreForecast()
        }
        refresh()
    }
    onRefresh: if (!requested || Math.abs(minute - requested) >= refreshMinutes) updateForecast()
    function updateForecast() {
        if (!location || loading) return
        requested = minute
        fetch.key = locationKey
        fetch.exec([executable,
            "weather-forecast", String(location.latitude), String(location.longitude)])
    }
    property Process request: Process {
        id: fetch
        property string key
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (key !== root.locationKey) {
                Qt.callLater(root.refresh)
                return
            }
            let result
            try { result = code === 0 ? JSON.parse(output.text) : null }
            catch (error) { result = null }
            root.failed = !root.valid(result)
            if (root.failed) return
            root.forecast = result
            if (root.rainSoon && Date.now() >= root.notifiedUntil) {
                root.notifiedUntil = Date.now() + 3600000
                root.alertRequested("Rain likely soon")
            }
            root.rememberForecast()
        }
    }
}

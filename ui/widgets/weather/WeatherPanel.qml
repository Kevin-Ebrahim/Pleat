pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Item {
    id: root
    required property var weather
    readonly property var tones: weather.tones
    readonly property var days: weather.forecast?.days ?? []
    readonly property bool narrow: width < 240
    readonly property int low: Math.min(...days.map(d => d.low))
    readonly property int high: Math.max(low + 1, ...days.map(d => d.high))
    property bool weekly: false
    onWeeklyChanged: if (weekly) rows.visited = true
    // A local hour can occur twice, and day indices change at midnight.
    property double selectedTime: 0
    readonly property int day: selectedTime
        ? Math.max(0, days.findIndex(d => d.hours[d.hours.length - 1].time >= selectedTime)) : 0
    // Keep the overnight window in place while scrubbing across midnight.
    property bool followToday: true
    readonly property bool todayView: !day || (followToday && day === 1)
    readonly property var hours: {
        const group = days[todayView ? 0 : day]?.hours ?? []
        if (!todayView || !group.length || group.length >= 8) return group
        return group.concat(days[1].hours.slice(0, 8 - group.length))
    }
    readonly property int selected: Math.max(0, hours.findIndex(h => h.time === selectedTime))
    readonly property var reading: hours[selected]
    readonly property var sky: reading ? weather.condition(reading.code, reading.daylight, tones) : null
    readonly property bool now: day === 0 && selected === 0
    readonly property int rowHeight: 36
    readonly property int forecastHeight: 7 * rowHeight + 6 * week.spacing
    implicitHeight: footer.y + footer.height

    property bool searching: false
    readonly property WeatherCityPicker cityPicker: picker.item as WeatherCityPicker
    PanelFocus { id: navigation; panel: root }
    function openSearch(control) {
        searching = true
        picker.active = true
        navigation.enter(control, cityPicker.searchField.input)
    }
    function closeSearch(byPointer = false) {
        searching = false
        cityPicker.reset()
        navigation.restore(byPointer)
    }
    function handleEscape() {
        if (!searching) return false
        closeSearch()
        return true
    }
    readonly property Component panelHeader: Component {
        Item {
            PanelButton {
                id: trigger
                visible: !root.searching
                x: -Style.rowInset
                width: Math.min(parent.width - x, name.implicitWidth + 2 * Style.rowInset + 23)
                height: parent.height
                tones: root.tones
                label: ""
                Accessible.name: "Choose city, " + name.text
                onActivated: root.openSearch(trigger)
                PanelTitle {
                    id: name
                    x: Style.rowInset
                    width: parent.width - 2 * x - 23
                    tones: root.tones
                    text: root.weather.location?.name ?? "Choose city"
                }
                Glyph {
                    x: name.x + name.width + 6
                    anchors.verticalCenter: parent.verticalCenter
                    size: 17
                    tint: root.tones.muted
                    icon: "󰅀"
                    fallback: "⌄"
                }
                PanelHint {
                    tones: root.tones
                    label: name.text
                    requested: name.truncated && (trigger.hovered || trigger.activeFocus)
                }
            }
            PanelBackButton {
                id: back
                visible: root.searching
                tones: root.tones
                onActivated: byPointer => root.closeSearch(byPointer)
            }
            PanelTitle {
                visible: root.searching
                x: back.titleX
                width: parent.width - x
                tones: root.tones
                text: "Choose city"
            }
        }
    }
    Loader {
        id: picker
        active: false
        width: parent.width
        visible: root.searching
        sourceComponent: WeatherCityPicker {
            weather: root.weather
            onChosen: (city, byPointer) => {
                root.weather.selectCity(city)
                root.closeSearch(byPointer)
            }
        }
    }

    Connections {
        target: root.weather
        function onAlertActivated() { root.inspectRain() }
        function onLocationKeyChanged() {
            root.weekly = false
            root.selectedTime = 0
            root.followToday = true
        }
    }

    function inspectRain() {
        if (searching) closeSearch(true)
        const end = weather.forecast?.rain_at
        if (!end) return
        for (let i = 0; i < days.length; ++i) {
            const next = days[i].hours.find(h => h.time >= end)
            if (!next) continue
            weekly = false
            followToday = i === 0
            selectedTime = next.time
            return
        }
    }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: root.narrow ? 11 : 12
        color: root.tones.muted
        textFormat: Text.PlainText
    }
    Column {
        id: status
        width: parent.width
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.searching && !root.reading
        spacing: 14
        Label {
            width: parent.width
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
            text: !root.weather.location ? "Choose a city above to see its forecast."
                : root.weather.failed && !root.weather.loading ? "Forecast unavailable" : "Getting forecast…"
        }
        PanelButton {
            width: 112
            visible: root.weather.failed
            enabled: !root.weather.loading
            anchors.horizontalCenter: parent.horizontalCenter
            tones: root.tones
            secondary: true
            label: enabled ? "Retry" : "Updating…"
            onActivated: root.weather.updateForecast()
        }
    }
    SegmentedControl {
        id: period
        visible: !root.searching && (!!root.reading || !!root.weather.location)
        enabled: !!root.reading
        opacity: enabled ? 1 : 0.5
        width: parent.width
        tones: root.tones
        accented: true
        labels: ["Hourly", "Week"]
        selectedIndex: Number(root.weekly)
        onChosen: index => root.weekly = index === 1
    }
    Column {
        y: period.height + 14
        width: parent.width
        visible: !root.searching && !!root.reading && !root.weekly
        spacing: 19
        Item {
            width: parent.width; height: 46
            Glyph {
                id: condition
                anchors.verticalCenter: parent.verticalCenter
                size: root.narrow ? 26 : 34
                family: root.tones.family
                tint: root.sky?.tint ?? root.tones.muted
                icon: root.sky?.icon ?? ""
                fallback: "☁"
            }
            Label {
                anchors.left: condition.right
                anchors.leftMargin: root.narrow ? 6 : 12
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: root.narrow ? 24 : 33
                font.bold: true
                color: root.tones.ink
                text: root.reading ? root.reading.temperature + "°" : ""
            }
            Column {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Label {
                    id: stamp
                    anchors.right: parent.right
                    text: !root.reading ? "" : root.now ? (root.weather.stale ? "Last reading" : "Now")
                        : root.days[root.day]?.name + " · " + String(root.reading.hour).padStart(2, "0") + ":00"
                }
                Label {
                    anchors.right: parent.right
                    color: root.tones.ink
                    font.pixelSize: root.narrow ? 11 : 13
                    text: root.sky?.label ?? ""
                }
            }
        }
        WeatherTimeline {
            id: chart
            width: parent.width
            tones: root.tones
            hours: root.hours
            today: root.todayView && !root.weather.stale
            selected: root.selected
            description: root.reading ? [stamp.text, root.sky?.label, root.reading.temperature + "°C", chance.text, wind.text].join(", ") : ""
            onInspected: index => {
                root.followToday = root.todayView
                root.selectedTime = root.todayView && !index ? 0 : root.hours[index].time
            }
        }
        Rectangle { width: parent.width; height: 1; color: root.tones.line }
        Item {
            width: parent.width; height: 18
            Label {
                id: chance
                text: root.reading?.chance == null ? "Precip. —" : root.reading.chance + "% precip."
            }
            Label {
                id: wind
                anchors.right: parent.right
                text: root.reading ? "Wind " + root.reading.wind + " km/h" : ""
            }
        }
    }
    Column {
        id: week
        y: period.height + 14
        width: parent.width
        visible: !root.searching && !!root.reading && root.weekly
        spacing: 2
        ListHover { id: hover }
        Repeater {
            id: rows
            property bool visited: false
            model: visited ? root.days.length : 0
            delegate: PanelButton {
                id: row
                required property int index
                readonly property var forecast: root.days[index] ?? {}
                readonly property var current: index === 0 && !root.weather.stale ? root.weather.current?.temperature : null
                readonly property var sky: root.weather.condition(forecast.code, true, root.tones)
                readonly property bool chosen: root.day === index
                width: week.width; height: root.rowHeight
                label: ""
                Accessible.name: [forecast.name, sky.label, forecast.low + "° to " + forecast.high + "°"].join(", ")
                    + (Number.isFinite(current) ? ", now " + current + "°" : "")
                Accessible.selected: chosen
                tones: root.tones
                activeFocusOnTab: chosen
                onActiveFocusChanged: if (activeFocus) hover.keyboardNavigation = true
                hoverEnabled: hover.hoverEnabled
                backgroundColor: chosen ? Qt.alpha(tones.accent, 0.16) : "transparent"
                Keys.onUpPressed: move(-1)
                Keys.onDownPressed: move(1)
                function move(step) {
                    hover.keyboardNavigation = true
                    rows.itemAt((index + step + rows.count) % rows.count).forceActiveFocus()
                }
                onActivated: byPointer => {
                    const hour = root.reading.hour
                    const next = forecast.hours.find(h => h.hour >= hour) ?? forecast.hours[0]
                    root.followToday = index === 0
                    if (!chosen) root.selectedTime = next.time
                    root.weekly = false
                    if (!byPointer) chart.focusChart()
                }
                Label {
                    x: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    color: row.chosen ? root.tones.accent : root.tones.ink
                    text: row.forecast.name ?? ""
                }
                Glyph {
                    x: root.narrow ? 50 : 60
                    anchors.verticalCenter: parent.verticalCenter
                    size: 17
                    family: root.tones.family
                    tint: row.sky.tint
                    icon: row.sky.icon
                    fallback: "☁"
                }
                Label {
                    anchors.right: track.left; anchors.rightMargin: 7
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.forecast.low + "°"
                }
                Rectangle {
                    id: track
                    function ratio(temp) { return (temp - root.low) / (root.high - root.low) }
                    function tint(temp) { return Qt.tint(Style.cool, Qt.alpha(Style.warm, ratio(temp))) }
                    function position(temp) { return height / 2 + ratio(temp) * (width - height) }
                    x: root.narrow ? 105 : 121
                    width: parent.width - x - 46; height: 5; radius: 3
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.tones.line
                    Rectangle {
                        x: Math.round(track.position(row.forecast.low) - height / 2)
                        width: Math.round(track.position(row.forecast.high) + height / 2) - x
                        height: track.height; radius: track.radius
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: track.tint(row.forecast.low) }
                            GradientStop { position: 1; color: track.tint(row.forecast.high) }
                        }
                    }
                    Rectangle {
                        visible: Number.isFinite(row.current)
                        anchors.verticalCenter: parent.verticalCenter
                        width: 9; height: 9; radius: width / 2
                        x: track.position(Math.max(root.low, Math.min(root.high, row.current ?? root.low))) - radius
                        color: root.tones.ink
                        border.width: 2; border.color: root.tones.paper
                    }
                }
                Label {
                    anchors.right: parent.right; anchors.rightMargin: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.tones.ink
                    text: row.forecast.high + "°"
                }
            }
        }
    }
    Item {
        id: footer
        visible: !root.searching && !!root.reading
        y: week.y + root.forecastHeight + 14
        width: parent.width; height: 29
        PanelButton {
            width: Math.min(160, parent.width - credit.width - 4)
            visible: root.weather.rainSoon || root.weather.stale
            enabled: !root.weather.stale || !root.weather.loading
            tones: root.tones
            fontSize: root.narrow ? 10 : 12
            label: root.weather.stale ? (enabled ? "Stale · Retry" : "Updating…")
                : root.narrow ? "Rain ≤30 min" : "Rain within 30 min"
            backgroundColor: Qt.alpha(tones.accent, 0.12)
            onActivated: byPointer => {
                if (root.weather.stale) root.weather.updateForecast()
                else {
                    root.inspectRain()
                    if (!byPointer) chart.focusChart()
                }
            }
        }
        PanelButton {
            id: credit
            anchors.right: parent.right
            tones: root.tones
            fontSize: 10
            label: "Open-Meteo ↗"
            labelColor: tones.muted
            labelOpacity: 0.78 + 0.22 * highlight
            Accessible.role: Accessible.Link
            Accessible.name: "Open-Meteo data licence"
            onActivated: Quickshell.execDetached(["xdg-open", "https://open-meteo.com/en/licence"])
        }
    }
}

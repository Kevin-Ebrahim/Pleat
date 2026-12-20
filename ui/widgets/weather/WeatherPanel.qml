pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

Column {
    id: root
    required property var weather
    readonly property var tones: weather.tones
    readonly property var days: weather.forecast?.days ?? []
    readonly property bool narrow: width < 240
    readonly property int low: Math.min(...days.map(d => d.low))
    readonly property int high: Math.max(low + 1, ...days.map(d => d.high))
    property bool weekly: false
    // A local hour can occur twice, and day indices change at midnight.
    property double selectedTime: 0
    readonly property int day: selectedTime
        ? Math.max(0, days.findIndex(d => d.hours.some(h => h.time === selectedTime))) : 0
    readonly property var hours: days[day]?.hours ?? []
    readonly property int selected: Math.max(0, hours.findIndex(h => h.time === selectedTime))
    readonly property var reading: hours[selected]
    readonly property var sky: reading ? weather.condition(reading.code, reading.daylight) : null
    readonly property bool now: day === 0 && selected === 0
    spacing: 14

    function inspectRain() {
        const end = weather.forecast?.rain_at
        if (!end) return
        for (let i = 0; i < days.length; ++i) {
            const next = days[i].hours.find(h => h.time >= end)
            if (!next) continue
            weekly = false
            selectedTime = next.time
            return
        }
    }
    Component.onCompleted: if (weather.openRain) {
        inspectRain()
        weather.openRain = false
    }

    component Label: Text {
        font.family: root.tones.family
        font.pixelSize: root.narrow ? 11 : 12
        color: root.tones.muted
        textFormat: Text.PlainText
    }
    Label {
        width: parent.width
        visible: !root.reading || root.weather.stale
        wrapMode: Text.Wrap
        text: !root.weather.location ? "Set latitude and longitude under location in your weather widget."
            : root.weather.stale ? "Showing the last forecast. Data may be out of date."
            : root.weather.failed ? "Forecast unavailable" : "Getting forecast…"
    }
    PanelButton {
        visible: root.weather.failed
        enabled: !root.weather.loading
        width: root.width
        tones: root.tones
        secondary: true
        label: enabled ? "Retry" : "Updating…"
        onActivated: root.weather.updateForecast()
    }
    SegmentedControl {
        id: period
        visible: !!root.reading
        width: parent.width
        tones: root.tones
        accented: true
        labels: ["Hourly", "Week"]
        selectedIndex: Number(root.weekly)
        onChosen: index => root.weekly = index === 1
    }
    Column {
        width: parent.width
        visible: !!root.reading && !root.weekly
        spacing: 12
        Item {
            width: parent.width; height: 46
            Glyph {
                id: condition
                anchors.verticalCenter: parent.verticalCenter
                size: root.narrow ? 26 : 34
                family: root.tones.family
                tint: root.tones.accent
                icon: root.sky?.icon ?? ""
                fallback: "☁"
            }
            Label {
                anchors.left: condition.right
                anchors.leftMargin: root.narrow ? 6 : 12
                anchors.verticalCenter: parent.verticalCenter
                font.pixelSize: root.narrow ? 24 : 33
                font.bold: true
                color: root.tones.accent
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
            today: !root.day
            selected: root.selected
            description: root.reading ? [stamp.text, root.sky?.label, root.reading.temperature + "°C", chance.text, wind.text].join(", ") : ""
            onInspected: index => root.selectedTime = !root.day && !index ? 0 : root.hours[index].time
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
        width: parent.width
        visible: root.weekly
        spacing: 2
        ListHover { id: hover }
        Repeater {
            id: rows
            model: root.days
            delegate: PanelButton {
                id: row
                required property int index
                required property var modelData
                readonly property var sky: root.weather.condition(modelData.code)
                readonly property bool chosen: root.day === index
                width: week.width; height: 36
                label: ""
                Accessible.name: [modelData.name, sky.label, modelData.low + "° to " + modelData.high + "°"].join(", ")
                Accessible.selected: chosen
                tones: root.tones
                hoverEnabled: hover.hoverEnabled
                backgroundColor: chosen ? Qt.alpha(tones.accent, 0.16) : "transparent"
                Keys.onUpPressed: move(-1)
                Keys.onDownPressed: move(1)
                function move(step) {
                    hover.keyboardNavigation = true
                    rows.itemAt((index + step + rows.count) % rows.count).forceActiveFocus()
                }
                onActivated: {
                    const hour = root.reading.hour
                    const next = modelData.hours.find(h => h.hour >= hour) ?? modelData.hours[0]
                    if (!chosen) root.selectedTime = next.time
                    root.weekly = false
                    if (!pointerActivation) chart.focusChart()
                }
                Label {
                    x: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    color: row.chosen ? root.tones.accent : root.tones.ink
                    text: row.modelData.name
                }
                Glyph {
                    x: root.narrow ? 50 : 60
                    anchors.verticalCenter: parent.verticalCenter
                    size: 17
                    family: root.tones.family
                    tint: root.tones.ink
                    icon: row.sky.icon
                    fallback: "☁"
                }
                Label {
                    anchors.right: track.left; anchors.rightMargin: 7
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.modelData.low + "°"
                }
                Rectangle {
                    id: track
                    x: root.narrow ? 105 : 121
                    width: parent.width - x - 46; height: 5; radius: 3
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.tones.line
                    Rectangle {
                        readonly property real unit: (track.width - height) / (root.high - root.low)
                        x: (row.modelData.low - root.low) * unit
                        width: height + (row.modelData.high - row.modelData.low) * unit
                        height: track.height; radius: track.radius
                        color: root.tones.accent
                    }
                }
                Label {
                    anchors.right: parent.right; anchors.rightMargin: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    color: root.tones.ink
                    text: row.modelData.high + "°"
                }
            }
        }
    }
    PanelButton {
        width: parent.width
        visible: root.weather.rainSoon
        tones: root.tones
        label: "Rain likely within 30 min"
        backgroundColor: Qt.alpha(tones.accent, 0.12)
        onActivated: root.inspectRain()
    }
    PanelButton {
        visible: !!root.reading
        anchors.right: parent.right
        tones: root.tones
        height: 24
        fontSize: 10
        label: "Open-Meteo ↗"
        labelColor: tones.muted
        labelOpacity: 0.78 + 0.22 * highlight
        Accessible.role: Accessible.Link
        Accessible.name: "Open-Meteo data licence"
        onActivated: Quickshell.execDetached(["xdg-open", "https://open-meteo.com/en/licence"])
    }
}

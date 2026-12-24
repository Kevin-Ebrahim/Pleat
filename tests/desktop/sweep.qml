pragma ComponentBehavior: Bound
import QtQuick
import QtCore
import Quickshell
import Quickshell.Io
import "components"
import "widgets"
import "widgets/media"
import "widgets/battery"
import "widgets/brightness"
import "widgets/network"
import "widgets/nightlight"
import "widgets/notifications"
import "widgets/quickaccess"
import "widgets/resources"
import "widgets/time"
import "widgets/weather"

// Developer gallery. Only fixture properties change between cases.
ShellRoot {
    id: root
    Settings {
        id: sample
        location: "file:" + Quickshell.statePath("widget-sweep.ini")
        property int mode: 0
        property int panel: 322
    }
    readonly property bool worst: sample.mode === 1 || sample.mode === 4
    property bool pending: false
    readonly property bool empty: sample.mode === 2
    readonly property int count: [3, 6, 0, 1, 1000][sample.mode]
    readonly property int content: sample.panel - 42
    readonly property var names: worst ? [
        "Aleksandra Wiśniewska-Kowalczyk’s headphones", "Jo", "👩🏽‍💻 工作用",
        "bartholomew.fitzgerald@northwind-industries-holdings.example.com",
        "شبكة المنزل 5G", "<b>Office</b> & Lab"
    ] : ["Studio", "Home", "Office"]
    IpcHandler {
        target: "sweep"
        function geometry(): string {
            const clipped = []
            let threads = ""
            function inspect(item, panel) {
                if (!item.visible || !item.opacity) return
                if (item.paintedWidth !== undefined && item.text) {
                    if (panel === resources && /^\d+ threads?$/.test(item.text)) threads = item.text
                    const x = item.mapToItem(panel, 0, 0).x
                    const overflow = panel === viewer ? item.paintedWidth > item.width + 1 || item.lineCount > 1 : item.truncated
                    if (overflow || x < -1 || x + item.paintedWidth > panel.width + 1)
                        clipped.push(item.text)
                }
                for (const child of item.children) inspect(child, panel)
            }
            inspect(resources, resources)
            inspect(setting, setting)
            inspect(night, night)
            inspect(outlook, outlook)
            inspect(viewer, viewer)
            return JSON.stringify([sample.mode, devices.results.length, threads, clipped])
        }
        function readings(loading: bool): void { root.pending = loading }
        function heights(): string { return JSON.stringify([setting.height, resources.height]) }
        function display(mode: int, width: int): void {
            sample.mode = mode
            sample.panel = width
        }
    }
    component Stack: Column {
        width: root.content
        spacing: 15
    }
    Binding {
        target: ResourceFeed
        property: "sample"
        value: {
            if (root.empty) return {}
            const threads = sample.mode === 3 ? 1 : root.worst ? 128 : 8
            return {
                cpu: {model: root.worst ? "AMD Ryzen Threadripper PRO 7985WX 64-Cores" : "Intel Core Ultra 7",
                    cores: Array.from({length: threads}, (_, i) => i === 2 ? null : i % 2 ? 100 : 0),
                    percent: 50, temperature: root.worst ? 102 : 54, watts: root.worst ? 350 : null, mhz: 4500},
                ram: {total: 33554432, available: 12582912, used: 20971520, reclaimable: 4194304, free: 8388608,
                    percent: 63, swap: root.worst ? 134217728 : 0, swapTotal: root.worst ? 268435456 : 8388608},
                gpu: {model: root.worst ? "NVIDIA H200 NVL" : "AMD Radeon RX 7600", percent: root.worst ? 100 : 0,
                    vram: root.pending ? 1024 : root.worst ? 135168 : 0, capacity: root.worst ? 144384 : 8192, watts: 55, fan: 1200}
            }
        }
    }
    PanelWindow {
        anchors { top: true; left: true }
        implicitWidth: Math.min(screen.width, gallery.width + 42)
        implicitHeight: Math.min(screen.height, 916)
        color: Style.paper
        Flickable {
            id: viewport
            anchors.fill: parent
            anchors.bottomMargin: controls.height + 16
            clip: true
            contentWidth: gallery.width + 42
            contentHeight: gallery.height + 28
            PanelScroll on contentY {}
        }
        Row {
            id: gallery
            parent: viewport.contentItem
            x: 21; y: 14; spacing: 42
            Stack {
                id: resources
                Repeater {
                    model: ["cpu", "ram", "gpu"]
                    delegate: ResourceDetails {
                        id: details
                        required property string modelData
                        width: resources.width
                        source: ResourceState {
                            spec: ({id: details.modelData, metrics: [details.modelData], monitor: ["btop"], popup: {duration: 0}})
                        }
                    }
                }
            }
            Stack {
                // Passive samples never invoke the user's theme or clipboard tools.
                enabled: false
                QuickAccessState {
                    id: quick
                    spec: ({id: "quick-access", label: "Quick Access"})
                    barWindow: null
                    readonly property string demo: Quickshell.env("PLEAT_EXECUTABLE").replace(/\/pleat$/, "/docs/images/pleat-demo.webp")
                    readonly property var images: Array.from({length: root.count}, (_, i) => ({
                        label: root.worst ? (i ? root.names[i % root.names.length] : "Screenshot — Q3 board review\n工作用 👩🏽‍💻 (revised) v12") : "Screenshot " + (i + 1),
                        value: demo, video: false
                    }))
                    catalog: ({screenshots: images, videos: [], wallpapers: images, wallpaper: root.empty ? null : 0,
                        theme: "dawn", themes: root.empty ? [] : [{value: "dawn",
                            label: root.worst ? "Tokyo Night High Contrast Extended Edition" : "Dawn",
                            colors: ["#5577ff", "#ef7777", "#ffcd75", "#93ca8b"]}]})
                }
                QuickAccessPanel { width: parent.width; access: quick }
                QuickViewer {
                    id: viewer
                    visible: !root.empty
                    width: parent.width
                    access: quick
                    entries: quick.images
                    wallpapers: false
                    position: 0
                    availableHeight: 400
                }
            }
            Stack {
                WeatherPanel {
                    id: outlook
                    width: parent.width
                    weather: WeatherState {
                        spec: ({id: "weather", source: "weather"})
                        forecast: {
                            if (root.empty) return null
                            const now = Math.floor(Date.now() / 1000)
                            const start = sample.mode === 3 ? 23 : root.worst ? 0 : 15
                            const days = ["Today", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"].map((name, i) => {
                                const first = i ? 0 : start
                                const repeat = root.worst && !i
                                const hours = Array.from({length: 24 - first + Number(repeat)}, (_, j) => {
                                    const hour = first + j - Number(repeat && j > 1)
                                    return {hour, time: now + (i * 24 + first + j - start + Number(i && root.worst)) * 3600,
                                        temperature: root.worst ? -18 + i : 22 - Math.abs(hour - 15),
                                        code: root.worst ? 67 : 2, daylight: hour > 6 && hour < 19,
                                        wind: root.worst ? 105 : 10, chance: j === 1 ? null : root.worst ? 100 : 0}
                                })
                                return {name, hours, code: [67, 95, 71, 0, 3, 48, 80][i],
                                    low: root.worst ? -18 + i : 7, high: root.worst ? -18 + i : 22}
                            })
                            return {days, rain_at: sample.mode === 3 ? now + 900 : null}
                        }
                    }
                }
            }
            Stack {
                MediaDetails {
                    width: parent.width
                    animate: false
                    media: MediaState {
                        spec: ({id: "sample", source: "media"})
                        function titleOf(item) {
                            return root.empty ? "" : root.worst
                                ? "How To Be A Great Engineer — Part 2 (extended edition)" : "Haldern"
                        }
                        data: ({artist: root.empty ? "" : root.worst ? root.names[0] : "Black Country, New Road",
                                album: root.worst ? root.names[3] : ""})
                    }
                }
                SearchList {
                    id: devices
                    width: parent.width
                    hint: "Search devices"
                    emptyMessage: "No devices"
                    entries: Array.from({length: root.count}, (_, i) => ({name: root.names[i % root.names.length]}))
                    delegate: DeviceRow {
                        searchList: devices
                        required property int index
                        label: entry.name
                        icon: ""; fallback: "W"; tones: Style
                        highlighted: index === 0
                        status: index ? "Saved" : "Connected"
                    }
                }
                WifiTraffic {
                    width: parent.width; tones: Style; iface: ""
                    samples: root.empty ? [] : [{down: root.worst ? 1073700000 : 230000, up: 12900}]
                }
                ListView {
                    width: parent.width; height: 252; clip: true
                    model: Math.min(root.count, 100)
                    spacing: 6
                    delegate: NotificationCard {
                        width: ListView.view.width
                        tones: Style; key: String(index)
                        app: root.names[index % root.names.length]
                        summary: root.worst ? root.names[3] : "New message"
                        body: index === 1 ? "" : root.worst ? "👋  <b>Update</b>\nPlease review the attached file." : "See you tomorrow"
                        urgent: root.worst && !index; unread: !index
                        time: 0; age: root.worst ? "31 Dec" : "Now"
                        expanded: false; animate: false; scrolling: false
                        onToggle: expanded = !expanded
                    }
                }
            }
            Stack {
                BatteryPanel {
                    width: parent.width
                    device: ""; symbol: ""
                    power: PowerProfileState {
                        available: false; setCommand: ["false"]
                        options: root.empty ? [] : profiles
                        current: root.worst ? "performance" : "balanced"
                    }
                    info: ({percent: root.worst ? 100 : 65, status: "Charging", charging: true, discharging: false,
                            energy: 42, capacity: 45, health: 85, seconds: root.empty ? 0 : root.worst ? 46740 : 2600, watts: root.worst ? 118.1 : 23.3})
                }
                BrightnessSettings {
                    width: parent.width
                    stateSource: ({tones: Style, display: {available: true, failed: false, maximum: 100, percent: 50},
                        readFailed: false, automation: {power: "battery", source: "battery",
                        prefs: {remember: true, battery: root.worst ? 100 : 25, ac: root.empty ? -1 : 100, idleMinutes: 10}}})
                }
                CommandState {
                    id: command
                    spec: ({id: "sample", slider: {label: root.worst ? "<b>Maximum</b> & minimum" : "Temperature",
                        field: "reading", min: 0, max: 10000, unit: root.worst ? "revolutions per minute" : "K",
                        low_label: root.worst ? "Minimum fan speed" : "Warmer", high_label: root.worst ? "Maximum fan speed" : "Cooler"}})
                    data: root.empty || root.pending ? {} : {reading: root.worst ? 9999 : 4000}
                }
                SliderControl { id: setting; width: parent.width; command: command; enabled: false }
                NightLightPanel {
                    id: night
                    width: parent.width
                    light: NightLightState {
                        spec: ({id: "sample-night", icon: "󰖔", slider: {label: "Temperature", min: 2000, max: 6500,
                               set: ["false", "{value}"], field: "temp", unit: "K", low_label: "Warmer", high_label: "Cooler"}})
                        data: ({enabled: true, temp: 4000})
                        Component.onCompleted: { prefs.daily = true; prefs.end = 1439 }
                    }
                }
            }
            Stack {
                TimerPanel {
                    width: parent.width
                    timer: TimerState { id: countdown; spec: ({id: "sample", source: "timer"}) }
                    Binding { target: countdown; property: "preset"; value: root.worst ? 359999 : 300; delayed: true }
                }
                StopwatchPanel {
                    width: parent.width
                    watch: StopwatchState {
                        spec: ({id: "sample", source: "stopwatch"})
                        base: root.worst ? 359990000 : 65000
                        laps: Array.from({length: root.count}, (_, i) => Math.floor((i + 1) * base / root.count))
                    }
                }
                WifiBrowser {
                    width: parent.width
                    stateSource: WidgetState { spec: ({id: "wifi"}) }
                    nearby: []
                    info: WifiInfo {
                        device: null; connection: null
                        profiles: Array.from({length: root.count}, (_, i) => ({name: root.names[i % root.names.length], uuid: String(i)}))
                    }
                }
                ChoiceList {
                    width: parent.width
                    title: "Power profile"; message: root.worst ? "Change failed" : ""
                    options: root.names.slice(0, Math.min(3, root.count)).map((label, i) => ({
                        label: root.worst && i === 1 ? "Local backup\nEncrypted drive\nNightly" : label,
                        detail: root.worst && i === 1 ? "1,284,319 of 2,309,915 files" : "",
                        value: label
                    }))
                    detailFor: option => option.detail
                    current: root.names[0]
                }
            }
            Stack {
                MonthGrid {
                    width: parent.width; tones: Style
                    today: new Date(2026, root.worst ? 8 : 1, 14); sunday: false
                }
                WorldClockState {
                    id: world
                    spec: ({id: "sample", source: "world-clock", label: "World clock",
                        cities: root.empty ? [] : root.worst ? ["America/Argentina/Buenos_Aires", "America/Port_of_Spain", "Asia/Kathmandu"] : ["Europe/London", "Asia/Tokyo"]})
                    twelveHour: root.worst
                }
                WorldClockPanel { width: parent.width; world: world }
                ClockState { id: clock; spec: ({id: "sample", source: "clock"}) }
                ClockPanel { width: parent.width; source: clock; clock: clock }
            }
        }
        Rectangle {
            id: controls
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom; anchors.bottomMargin: 8
            width: modes.width + 8; height: modes.height + 8; radius: 19; color: "#bbb"
            Grid {
                id: modes
                anchors.centerIn: parent
                readonly property int buttonWidth: 98
                columns: Math.max(1, Math.floor((viewport.width - 24) / buttonWidth))
                Repeater {
                    model: ["Demo data", "Worst case", "Empty", "One", "1,000 rows"]
                    delegate: Rectangle {
                        required property int index
                        required property string modelData
                        width: modes.buttonWidth; height: 30; radius: 15
                        color: sample.mode === index ? "white" : "transparent"
                        Text { anchors.centerIn: parent; text: parent.modelData; font.pixelSize: 13 }
                        MouseArea { anchors.fill: parent; onClicked: sample.mode = parent.index }
                    }
                }
            }
        }
    }
}

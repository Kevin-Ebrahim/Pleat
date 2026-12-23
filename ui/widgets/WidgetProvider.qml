pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."
import "aiusage"
import "audio"
import "battery"
import "bluetooth"
import "brightness"
import "camera"
import "media"
import "network"
import "nightlight"
import "notifications"
import "quickaccess"
import "time"
import "recording"
import "resources"
import "tray"
import "weather"

Loader {
    id: root
    required property var slot
    readonly property Component leading: item instanceof TrayState ? pins : null
    readonly property Component replacement: (item as ResourceState)?.metrics.length > 1 ? metricsFace : null
    Component {
        id: pins
        TrayFace { slot: root.slot; tray: root.item as TrayState }
    }
    Component {
        id: metricsFace
        ResourceFace {
            source: root.item as ResourceState
            popupOpen: root.slot.popupOpen
            onClicked: (gesture, byPointer) => root.slot.click(gesture, byPointer)
        }
    }

    sourceComponent: {
        switch (root.slot.spec.source) {
        case "clock":
        case "calendar": return dates
        case "timer": return timer
        case "stopwatch": return stopwatch
        case "recording": return recording
        case "microphone": return microphone
        case "camera": return camera
        case "world-clock": return world
        case "ai-usage": return aiUsage
        case "audio": return audio
        case "brightness": return brightness
        case "bluetooth": return bluetooth
        case "media": return media
        case "network": return network
        case "night-light": return root.slot.spec.missing_omarchy ? null : nightLight
        case "notifications": return notifications
        case "quick-access": return quickAccess
        case "battery": return battery
        case "weather": return weather
        case "resources": return resourceState
        case "tray": return systemTray
        default: return root.slot.spec.activity ? customActivity : command
        }
    }
    Component {
        id: dates
        ClockState {
            spec: root.slot.spec
            anchor: calendar ? (root.slot.islandPage.selected ? root.slot.islandPage : root.slot.page).host.anchor?.provider ?? null : null
        }
    }
    Component { id: timer; TimerState { spec: root.slot.spec } }
    Component { id: recording; RecordingState { spec: root.slot.spec } }
    Component { id: camera; CameraState { spec: root.slot.spec } }
    Component { id: stopwatch; StopwatchState { spec: root.slot.spec } }
    Component { id: world; WorldClockState { spec: root.slot.spec; twelveHour: root.slot.twelveHour } }
    Component {
        id: microphone
        MicrophoneState {
            spec: root.slot.spec
            panelOpen: root.slot.islandPage?.presented ?? false
        }
    }
    Component { id: audio; AudioState { spec: root.slot.spec } }
    Component { id: brightness; BrightnessState { spec: root.slot.spec } }
    Component { id: bluetooth; BluetoothState { spec: root.slot.spec } }
    Component { id: media; MediaState { spec: root.slot.spec } }
    Component { id: network; NetworkState { spec: root.slot.spec } }
    Component { id: notifications; NotificationsState { spec: root.slot.spec } }
    Component { id: quickAccess; QuickAccessState { spec: root.slot.spec; barWindow: root.QsWindow.window } }
    Component { id: resourceState; ResourceState { spec: root.slot.spec } }
    Component { id: systemTray; TrayState { spec: root.slot.spec } }
    Component { id: battery; BatteryState { spec: root.slot.spec } }
    Component { id: aiUsage; AiUsageState { spec: root.slot.spec } }
    Component { id: weather; WeatherState { spec: root.slot.spec } }
    Component { id: nightLight; NightLightState { spec: root.slot.spec } }
    Component { id: customActivity; CustomActivity { spec: root.slot.spec } }
    Component { id: command; CommandState { spec: root.slot.spec } }
}

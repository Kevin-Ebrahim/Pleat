pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "../time/Duration.js" as Duration

WidgetState {
    id: root
    readonly property var reading: RecordingFeed.reading
    active: !!reading
    failed: RecordingFeed.failed
    activityText: active ? Duration.clock(reading.seconds) : ""
    suffix: active ? Duration.clock(reading.seconds, true) : ""
    data: ({running: active, seconds: reading?.seconds ?? 0, stopping: RecordingFeed.stopping})
    indicatorPriority: 2
    activityIndicator: Component {
        Item {
            Rectangle {
                anchors.centerIn: parent
                width: 9; height: 9; radius: width / 2
                color: root.tones.accent
            }
        }
    }
    activityShortcut: ActivityShortcut {
        actionId: root.reading?.session ?? ""
        label: RecordingFeed.stopping ? "Stopping recording" : "Stop recording"
        icon: "󰓛"
        fallback: "■"
        tinted: true
        enabled: root.active && !RecordingFeed.stopping
        onActivated: RecordingFeed.stop()
    }
    readonly property Connections events: Connections {
        target: RecordingFeed
        function onStopped(seconds) { root.activityCompleted("Stopped · " + Duration.clock(seconds)) }
    }
    panel: Component { RecordingPanel { capture: root } }
    compactPanel: panel
}

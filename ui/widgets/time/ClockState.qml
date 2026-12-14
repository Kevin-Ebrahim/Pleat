pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../.."

WidgetState {
    id: root
    readonly property bool calendar: spec.source === "calendar"
    readonly property string format: spec.format ?? (calendar ? "dd" : "HH:mm")
    readonly property string dateFormat: spec.date_format ?? "dddd, d MMMM yyyy"
    property SystemClock clock: SystemClock {
        precision: root.format.includes("s") ? SystemClock.Seconds : SystemClock.Minutes
    }
    readonly property date now: clock.date
    suffix: Qt.formatDateTime(now, format)
    data: ({date: Qt.formatDate(now, dateFormat), time: calendar ? Qt.formatTime(now, "HH:mm") : suffix})
    panel: Component { ClockPanel { source: root } }
}

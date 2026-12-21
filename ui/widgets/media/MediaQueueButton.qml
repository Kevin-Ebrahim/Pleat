import QtQuick
import "../.."

PanelIconButton {
    required property MediaPages panel
    Component.onCompleted: panel.queueButton = this
    visible: panel.queue.available && !panel.showingQueue
    tones: panel.tones
    label: "Up next"
    icon: "󰲸"
    fallback: "≡"
    onActivated: byPointer => panel.showQueue(true, byPointer)
}

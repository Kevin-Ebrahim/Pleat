import QtQuick
import ".."

PanelIconButton {
    x: -8
    label: "Back"
    icon: "󰅁"
    fallback: "‹"
    size: 22
    readonly property real titleX: x + width + 5
}

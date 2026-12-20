import QtQuick
import Quickshell.Services.SystemTray
import "../.."

PanelIconButton {
    id: pin
    required property TrayState tray
    required property SystemTrayItem entry
    property bool compact: false
    tones: tray.tones
    accented: tray.isPinned(entry)
    Accessible.checkable: true
    Accessible.checked: accented
    label: accented ? "Unpin from bar" : "Pin to bar"
    icon: accented ? "󰐃" : "󰤱"
    fallback: accented ? "✓" : "+"
    iconRotation: 36
    onActivated: tray.togglePin(entry)
    PanelHint {
        tones: pin.tones
        requested: pin.hovered && !pin.pressed
        label: pin.label
        useWindowBounds: pin.compact
        topBoundary: pin.compact ? pin : null
    }
}

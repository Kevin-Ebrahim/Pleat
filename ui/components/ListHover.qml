import QtQuick
import ".."

// Keep the pointer handler on the visual list. A Behavior has no parent item.
HoverHandler {
    id: root
    required property PanelScroll scrollBehavior
    property bool keyboardNavigation: false
    readonly property bool hoverEnabled: !scrollBehavior.scrolling && !keyboardNavigation
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    readonly property point cursorPosition: point.scenePosition
    onCursorPositionChanged: keyboardNavigation = false
    property Connections wheel: Connections {
        target: root.scrollBehavior
        function onScrolled() { root.keyboardNavigation = false }
    }
}

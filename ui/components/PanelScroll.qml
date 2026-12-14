pragma ComponentBehavior: Bound
import QtQuick
import ".."

// Attach to contentY on a ListView or Flickable. Only wheel writes animate.
Behavior {
    id: root
    property WidgetState widget: null
    readonly property Flickable view: targetProperty.object as Flickable
    readonly property var outer: {
        for (let item = view?.parent; item; item = item.parent) {
            if (item.panelScroll) return item.panelScroll
        }
        return null
    }
    readonly property real speed: widget?.spec.trackpad_speed ?? outer?.speed ?? LiveConfig.config.trackpad_speed ?? 2
    readonly property bool scrolling: view.moving || wheel.active || glide.running
    readonly property real bottomY: view.originY + Math.max(0, view.contentHeight - view.height)
    property real destination: 0
    signal scrolled()

    enabled: false
    SmoothedAnimation {
        id: glide
        velocity: -1
        duration: 180
        reversingMode: SmoothedAnimation.Immediate
    }

    function stop() {
        // A direct write interrupts the Behavior at the visible position.
        if (glide.running) view.contentY = Math.max(view.originY, Math.min(bottomY, Math.round(view.contentY)))
    }
    onBottomYChanged: if (destination > bottomY) stop()
    property Connections movement: Connections {
        target: root.view
        function onMovementStarted() {
            root.stop()
            root.scrolled()
        }
    }

    function scroll(angle, pixels, phase) {
        // Wayland supplies pixels for wheel notches too. A phased gesture
        // can round to zero pixels between small movements.
        const precise = phase !== Qt.NoScrollPhase || !angle
        const delta = precise ? -pixels * speed : -angle / 120 * 60
        if (!delta) return
        // Accumulate wheel ticks. Reverse from the visible position.
        const animate = !precise && !Style.reduced
        const continuing = animate && glide.running && (destination - view.contentY) * delta > 0
        const start = continuing ? destination : view.contentY
        if (delta > 0 ? start >= bottomY : start <= view.originY) {
            if (!continuing) stop()
            if (outer?.view.interactive) outer.scroll(angle, pixels, phase)
            return
        }
        outer?.stop()
        scrolled()
        if (view.flicking) view.cancelFlick()
        destination = Math.max(view.originY, Math.min(bottomY, start + delta))
        enabled = animate
        view.contentY = destination
        enabled = false
    }

    // Let nested lists and sliders handle their own input first.
    property Item input: Item {
        parent: root.view.contentItem
        width: root.view.width
        height: root.view.height
        y: root.view.contentY
        z: -1
        enabled: root.view.interactive && root.view.contentHeight > root.view.height
        WheelHandler {
            id: wheel
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => root.scroll(event.angleDelta.y, event.pixelDelta.y, event.phase)
        }
    }
}

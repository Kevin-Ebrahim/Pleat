pragma ComponentBehavior: Bound
import QtQuick
import ".."
import "Scroll.js" as Scroll

// Attach to contentY or contentX on a ListView or Flickable. Only wheel writes animate.
Behavior {
    id: root
    property WidgetState widget: null
    readonly property bool horizontal: targetProperty.name === "contentX"
    readonly property real origin: horizontal ? view.originX : view.originY
    readonly property real offset: horizontal ? view.contentX : view.contentY
    readonly property real limit: horizontal ? origin + Math.max(0, view.contentWidth - view.width) : bottomY
    readonly property Flickable view: targetProperty.object as Flickable
    readonly property var outer: {
        for (let item = view?.parent; item; item = item.parent) {
            if (item.panelScroll) return item.panelScroll
        }
        return null
    }
    property real speed: widget?.spec.trackpad_speed ?? outer?.speed ?? LiveConfig.config.trackpad_speed ?? 2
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

    function setOffset(value) {
        if (horizontal) view.contentX = value
        else view.contentY = value
    }

    function stop() {
        // A direct write interrupts the Behavior at the visible position.
        if (glide.running) setOffset(Math.max(origin, Math.min(limit, Math.round(offset))))
    }
    onLimitChanged: if (destination > limit) stop()
    property Connections movement: Connections {
        target: root.view
        function onMovementStarted() {
            root.stop()
            root.scrolled()
        }
    }

    function scroll(angle, pixels, phase) {
        const delta = Scroll.distance(angle, pixels, phase, speed)
        if (!delta) return
        // Accumulate wheel ticks. Reverse from the visible position.
        const animate = !Scroll.precise(angle, phase) && !Style.reduced && widget?.tones.motionEnabled !== false
        const continuing = animate && glide.running && (destination - offset) * delta > 0
        const start = continuing ? destination : offset
        if (delta > 0 ? start >= limit : start <= origin) {
            if (!continuing) stop()
            if (outer?.view.interactive) outer.scroll(angle, pixels, phase)
            return
        }
        outer?.stop()
        scrolled()
        if (view.flicking) view.cancelFlick()
        destination = Math.max(origin, Math.min(limit, start + delta))
        enabled = animate
        setOffset(destination)
        enabled = false
    }

    // Let nested lists and sliders handle their own input first.
    property Item input: Item {
        parent: root.view.contentItem
        width: root.view.width
        height: root.view.height
        x: root.view.contentX
        y: root.view.contentY
        z: -1
        enabled: root.view.interactive && root.limit > root.origin
        WheelHandler {
            id: wheel
            target: null
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => root.scroll(event.angleDelta.y, event.pixelDelta.y, event.phase)
        }
    }
}

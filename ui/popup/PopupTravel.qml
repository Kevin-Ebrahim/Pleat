import QtQuick
import ".."

// Both layouts follow one frame. Retarget from the last visible frame,
// including a partly opened panel or a switch already in flight.
QtObject {
    id: root
    required property PopupHost sideHost
    required property PopupHost islandHost
    property PopupHost destination: null
    readonly property bool active: !!destination
    property real progress: 0
    property real fadeLevel: 1
    readonly property real opacity: active ? mix(start.opacity, 1) * fadeLevel : 1
    property var start: null
    readonly property real x: active ? mix(start.x, destination.restingX) : 0
    // Leave the clock row early on departure and enter it late on arrival.
    readonly property real y: {
        if (!active) return 0
        const delta = destination.restingY - start.y
        const lift = delta < 0 ? Math.pow(progress, 6) : 1 - Math.pow(1 - progress, 6)
        return start.y + delta * lift
    }
    readonly property real width: active ? mix(start.width, destination.restingWidth) : 0
    readonly property real height: active ? mix(start.height, destination.restingHeight) : 0
    readonly property real sideBlend: active ? mix(start.side, destination === sideHost ? 1 : 0) : 0
    readonly property real islandBlend: active ? mix(start.island, destination === islandHost ? 1 : 0) : 0
    readonly property real reveal: active ? mix(start.reveal, destination === islandHost ? 1 : 0) : 0

    // A reversal can leave the width ahead of the body at handoff.
    readonly property var anchoredSpan: active && start.span !== undefined
        ? mix(start.span, destination === islandHost ? 1 : 0) : undefined

    function mix(from, to) {
        return from + (to - from) * progress
    }

    // During a fold the content scales about its centre. Capture the point
    // that becomes the travel origin before switching to the top-right pivot.
    function contentFrame(host, from) {
        if (!active && host !== from) return {scale: Style.popupTravelScale, x: 0, y: 0}
        const view = host.viewport
        if (host.joined) return {scale: view.scale, x: 0, y: 0}
        const corner = view.mapToItem(host, view.width, 0)
        return {scale: view.scale, x: corner.x - host.width, y: corner.y}
    }

    function begin(from, to) {
        slide.stop()
        fade.stop()
        slide.duration = Style.popupSwitchMs(from.x + from.width / 2, to.origin)
        const header = from.joined && !active ? from.triggerSize : 0
        start = {
            x: from.x, y: from.y - header, width: from.width, height: from.height + header,
            opacity, islandFrame: contentFrame(islandHost, from), sideFrame: contentFrame(sideHost, from),
            reveal: active ? reveal : islandHost.reveal, span: islandHost.anchoredSpan,
            island: active ? islandBlend : from === islandHost ? Style.popupSwitchBlend(islandHost.viewport.opacity) : 0,
            side: active ? sideBlend : from === sideHost ? Style.popupSwitchBlend(sideHost.viewport.opacity) : 0
        }
        fadeLevel = 1
        progress = 0
        destination = to
        slide.start()
    }

    function dismiss(immediate) {
        slide.stop()
        if (immediate) finish()
        else fade.start()
    }

    function finish() {
        slide.stop()
        fade.stop()
        destination = null
        sideHost.settle()
        islandHost.settle()
    }

    property NumberAnimation slide: NumberAnimation {
        target: root; property: "progress"; to: 1
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.popupSwitchEase
        onFinished: root.finish()
    }
    property NumberAnimation fade: NumberAnimation {
        target: root; property: "fadeLevel"; to: 0
        duration: Style.dismissMs
        onFinished: root.finish()
    }
}

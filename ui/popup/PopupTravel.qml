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
    property real opacity: 1
    property var start: null
    readonly property real x: active ? mix(start.x, destination.restingX) : 0
    readonly property real y: active ? mix(start.y, destination.restingY) : 0
    readonly property real width: active ? mix(start.width, destination.restingWidth) : 0
    readonly property real height: active ? mix(start.height, destination.restingHeight) : 0
    readonly property real sideBlend: active ? mix(start.side, destination === sideHost ? 1 : 0) : 0
    readonly property real islandBlend: active ? mix(start.island, destination === islandHost ? 1 : 0) : 0
    readonly property real reveal: active ? mix(start.reveal, destination === islandHost ? 1 : 0) : 0

    function mix(from, to) {
        return from + (to - from) * progress
    }

    function begin(from, to) {
        slide.stop()
        fade.stop()
        const header = from.joined && !active ? from.triggerSize : 0
        start = {
            x: from.x, y: from.y - header, width: from.width, height: from.height + header,
            reveal: active ? reveal : islandHost.reveal,
            island: from === islandHost || active ? Math.sqrt(islandHost.viewport.opacity) : 0,
            side: from === sideHost || active ? Math.sqrt(sideHost.viewport.opacity) : 0
        }
        opacity = 1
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
        duration: Style.popupSwitchMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.layoutEase
        onFinished: root.finish()
    }
    property NumberAnimation fade: NumberAnimation {
        target: root; property: "opacity"; to: 0
        duration: Style.dismissMs
        onFinished: root.finish()
    }
}

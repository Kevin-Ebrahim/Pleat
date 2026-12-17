import QtQuick

// A single horizontal grab leaves vertical flicks to the enclosing list.
DragHandler {
    id: swipe
    required property Translate offset
    required property real distance
    required property bool animate
    property bool allowLeft: true
    property bool allowRight: true
    signal dismissed()

    target: null
    yAxis.enabled: false
    cursorShape: Qt.ClosedHandCursor
    property bool aborted: false
    property real start: 0
    property double lastMove: 0
    readonly property bool armed: Math.abs(offset.x) >= distance / 3
    onActiveChanged: if (active) {
        aborted = false
        settle.stop()
        start = offset.x
    }
    onActiveTranslationChanged: if (active && !aborted) {
        const x = start + activeTranslation.x
        offset.x = (x < 0 ? allowLeft : allowRight) ? x : 0
        lastMove = Date.now()
    }
    function cancel() {
        aborted = true
        if (animate) settle.start()
        else offset.x = 0
    }
    onGrabChanged: (transition, point) => {
        if (transition !== PointerDevice.UngrabExclusive && transition !== PointerDevice.CancelGrabExclusive) return
        if (aborted) return
        // A pause before release discards the velocity of the last movement.
        const flick = Date.now() - lastMove < 90 && Math.abs(offset.x) >= 20
            && Math.sign(offset.x) * point.velocity.x > 550
        if (enabled && transition === PointerDevice.UngrabExclusive && (armed || flick)) dismissed()
        else cancel()
    }
    property NumberAnimation settle: NumberAnimation {
        target: swipe.offset; property: "x"; to: 0
        duration: 210
        easing.type: Easing.OutCubic
    }
}

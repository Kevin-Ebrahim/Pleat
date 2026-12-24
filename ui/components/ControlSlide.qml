import QtQuick
import ".."

// Animate only the writes requested by the caller. Disabling motion also
// settles an in-flight slide, even if its destination hasn't changed.
NumberAnimation {
    id: slide
    required property bool motionEnabled
    required property real destination
    property var shouldAnimate: (fromValue, toValue) => true
    readonly property bool allowed: motionEnabled && !Style.reduced
    property real value: 0
    property bool ready: false
    target: slide
    property: "value"
    duration: Style.navigationMs
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Style.feedbackEase

    Component.onCompleted: {
        value = destination
        ready = true
    }
    onAllowedChanged: if (!allowed && running) complete()
    onDestinationChanged: {
        stop()
        if (ready && allowed && value !== destination && shouldAnimate(value, destination)) {
            to = destination
            start()
        } else value = destination
    }
}

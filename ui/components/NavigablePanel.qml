import QtQuick
import ".."

Item {
    id: root
    required property var tones
    required property real contentHeight
    readonly property PanelFocus navigationFocus: PanelFocus { panel: root }
    property real progress: 1
    property int backDuration: Style.navigationMs
    property bool animateLateResize: false
    readonly property real slide: slideOffset(progress, navigation.forward)

    function slideOffset(amount, forward) {
        return Style.reduced ? 0 : (forward ? 6 : -6) * (1 - amount)
    }

    // Start before switching views so the height change follows the same input.
    function navigate(byPointer, forward = true) {
        if (!byPointer || !navigation.duration) {
            finishNavigation()
            return 0
        }
        if (navigation.running) navigation.stop()
        else progress = 0
        navigation.forward = forward
        navigation.start()
        return navigation.duration
    }

    function finishNavigation() {
        navigation.complete()
        resize.complete()
    }

    NumberAnimation {
        id: navigation
        property bool forward: true
        target: root; property: "progress"; to: 1
        duration: !root.enabled || root.tones.motionEnabled === false ? 0
            : Style.reduced ? Style.feedbackMs : forward ? Style.navigationMs : root.backDuration
        onDurationChanged: if (running || !duration) root.finishNavigation()
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
    // Keep resize interruptible even when the new view lays out a frame later.
    onContentHeightChanged: {
        resize.stop()
        if ((navigation.running || animateLateResize) && navigation.duration && !Style.reduced) {
            resize.to = contentHeight
            resize.start()
        } else implicitHeight = contentHeight
    }
    NumberAnimation {
        id: resize
        target: root; property: "implicitHeight"
        duration: navigation.forward ? Style.navigationMs : root.backDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }
}

import QtQuick
import ".."

PanelButton {
    id: button
    property bool expanded: false
    property real reveal: 0
    readonly property bool motionEnabled: enabled && tones.motionEnabled
    readonly property bool showing: expanded || reveal > 0
    // Keep the content in the layout until its reduced-motion fade finishes.
    readonly property real heightFraction: Style.reduced ? Number(showing) : reveal
    readonly property real chevronRotation: 180 * (Style.reduced ? Number(expanded) : reveal)
    signal transition(bool animated, bool byPointer)

    width: parent.width
    height: 34
    labelOpacity: 0
    Accessible.expandable: true
    Accessible.expanded: expanded
    onActivated: byPointer => toggle(byPointer)
    onMotionEnabledChanged: if (!motionEnabled && unfold.running) {
        unfold.complete()
        transition(false, false)
    }
    function expand(byPointer = false) {
        if (!expanded) toggle(byPointer)
        else if (!byPointer && unfold.running) unfold.complete()
    }
    function collapseAndFocus() {
        if (!expanded) return false
        toggle()
        forceActiveFocus()
        return true
    }
    function toggle(byPointer = false) {
        unfold.stop()
        expanded = !expanded
        const animate = byPointer && motionEnabled
        if (animate) unfold.start()
        else reveal = Number(expanded)
        transition(animate, byPointer)
    }
    NumberAnimation {
        id: unfold
        target: button; property: "reveal"; to: Number(button.expanded)
        duration: Style.reduced ? Style.feedbackMs : button.expanded ? 200 : Style.navigationMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
    }
}

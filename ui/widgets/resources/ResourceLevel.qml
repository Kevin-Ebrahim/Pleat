pragma ComponentBehavior: Bound
import QtQuick
import "../.."

QtObject {
    id: root
    required property real targetValue
    required property bool motionEnabled
    readonly property bool animate: motionEnabled && !Style.reduced
    property real value: -1

    // Negative values mark gaps. The first real sample should appear immediately.
    function updateValue() {
        transition.stop()
        if (animate && value >= 0 && targetValue >= 0 && value !== targetValue) {
            transition.to = targetValue
            transition.start()
        } else value = targetValue
    }
    onTargetValueChanged: updateValue()
    onAnimateChanged: if (!animate) updateValue()
    property NumberAnimation transition: NumberAnimation {
        target: root
        property: "value"
        duration: Style.navigationMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.hoverEase
    }
}

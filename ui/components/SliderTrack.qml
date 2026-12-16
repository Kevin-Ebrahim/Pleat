import QtQuick
import ".."

SliderInput {
    id: track
    required property real fraction
    property var colors
    property bool filled: false
    property int thumbSize: 18
    property real hoverScale: 1
    property real minimumAnimationDistance: 0
    property bool animateSeek: filled
    property real lastX: 0
    property real dragRatio: 0
    property real dragOffset: 0
    signal seek(real ratio)

    height: 36
    opacity: enabled ? 1 : 0.4
    function move(mouse) {
        const travel = Math.max(1, width - thumbSize)
        const position = (mouse.x - thumbSize / 2) / travel
        const precise = fineControl && (mouse.modifiers & Qt.ShiftModifier)
        const next = precise ? dragRatio + (mouse.x - lastX) / (travel * 5) : position + dragOffset
        dragRatio = Math.max(0, Math.min(1, next))
        // Releasing Shift mid-drag must not jump to the pointer.
        if (precise) dragOffset = dragRatio - position
        lastX = mouse.x
        seek(dragRatio)
    }
    onPressed: mouse => {
        lastX = mouse.x
        dragOffset = 0
        dragRatio = fraction
        move(mouse)
    }
    onPositionChanged: mouse => { if (pressed) move(mouse) }
    Rectangle {
        anchors.centerIn: parent
        width: parent.width; height: track.thumbSize / 2; radius: height / 2
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: track.colors?.[0] ?? track.tones.line }
            GradientStop { position: 0.5; color: track.filled ? track.tones.line : track.colors?.[1] ?? track.tones.muted }
            GradientStop { position: 1; color: track.filled ? track.tones.line : track.colors?.[2] ?? track.tones.accent }
        }
        Rectangle {
            visible: track.filled
            width: thumb.x + thumb.width / 2
            height: parent.height; radius: parent.radius
            color: track.tones.accent
        }
    }
    Rectangle {
        id: thumb
        visible: track.enabled
        x: (parent.width - width) * track.fraction
        anchors.verticalCenter: parent.verticalCenter
        width: track.thumbSize; height: width; radius: width / 2
        border.width: 2; border.color: track.tones.paper
        color: track.tones.ink
        scale: Style.reduced || !track.tones.motionEnabled ? 1 : track.pressed ? 1.13 : track.containsMouse ? track.hoverScale : 1
        Behavior on scale {
            enabled: track.tones.motionEnabled && !Style.reduced
            NumberAnimation { duration: track.pressed ? Style.pressMs : Style.feedbackMs; easing.type: Easing.OutCubic }
        }
        Behavior on x {
            enabled: track.animateSeek && track.tones.motionEnabled && track.visible && !track.pressed && !Style.reduced
            onTargetValueChanged: {
                glide.duration = Math.abs(targetValue - thumb.x) < track.minimumAnimationDistance
                    ? 0 : track.fineControl ? 160 : 120
            }
            NumberAnimation {
                id: glide
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
    }
}

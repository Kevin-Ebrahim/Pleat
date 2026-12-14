import QtQuick

MouseArea {
    id: track
    required property var tones
    required property real fraction
    required property string label
    property var colors
    property bool filled: false
    property real minimumAnimationDistance: 0
    property int thumbSize: 18
    signal seek(real ratio)
    signal scroll(int delta)
    signal nudge(int steps)

    height: 36
    activeFocusOnTab: enabled
    preventStealing: true
    opacity: enabled ? 1 : 0.4
    cursorShape: Qt.PointingHandCursor
    function move(position) {
        seek(Math.max(0, Math.min(1, (position - thumbSize / 2) / (width - thumbSize))))
    }
    onPressed: mouse => { forceActiveFocus(); move(mouse.x) }
    onPositionChanged: mouse => { if (pressed) move(mouse.x) }
    onWheel: wheel => scroll(wheel.angleDelta.y)
    Keys.onRightPressed: nudge(1)
    Keys.onLeftPressed: nudge(-1)
    Accessible.role: Accessible.Slider
    Accessible.name: label
    Accessible.onIncreaseAction: nudge(1)
    Accessible.onDecreaseAction: nudge(-1)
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
        border.width: 2; border.color: track.activeFocus && !track.pressed ? track.tones.accent : track.tones.paper
        color: track.tones.ink
        scale: track.pressed ? 1.13 : 1
        Behavior on scale { enabled: !Style.reduced; NumberAnimation { duration: 95 } }
        Behavior on x {
            enabled: track.filled && track.visible && !track.pressed && !Style.reduced
            onTargetValueChanged: {
                const distance = Math.abs(targetValue - thumb.x)
                glide.duration = distance < track.minimumAnimationDistance ? 0 : 120
            }
            NumberAnimation { id: glide; easing.type: Easing.OutCubic }
        }
    }
}

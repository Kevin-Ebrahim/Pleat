import QtQuick
import ".."

MouseArea {
    id: root
    required property var tones
    required property bool checked
    required property string label
    property bool busy: false
    property bool animate: true
    // A provider preview also covers commands started outside the switch.
    // Otherwise only preview the switch's own request while busy.
    property var requested: null
    property var preview: null
    readonly property bool displayedChecked: preview ?? requested ?? checked
    onBusyChanged: if (!busy) requested = null
    signal toggled(bool byPointer)

    width: track.width + 2 * Style.switchInset
    height: 36
    opacity: enabled ? 1 : 0.45
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    activeFocusOnTab: enabled
    Accessible.role: Accessible.CheckBox
    Accessible.name: label
    Accessible.checked: checked
    Accessible.onPressAction: activate()
    Keys.onSpacePressed: activate()
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    onClicked: activate(true)
    function activate(byPointer = false) {
        if (!enabled || busy) return
        animate = byPointer
        const target = !checked
        toggled(byPointer)
        if (busy) requested = target
    }

    HoverGlow {
        id: glow
        targetFace: track
        base: trackFade.value
        paper: root.tones.paper
        hovered: root.enabled && (!root.busy || root.requested !== null) && root.containsMouse
        motionEnabled: root.tones.motionEnabled
    }
    FocusRing { tones: root.tones; radius: height / 2 }
    Rectangle {
        id: track
        anchors.centerIn: parent
        width: 42; height: 24; radius: 12
        color: glow.fill
        scale: root.pressed && root.containsMouse && !root.busy && root.tones.motionEnabled && !Style.reduced ? 0.97 : 1
        Behavior on scale {
            enabled: root.tones.motionEnabled && !Style.reduced
            NumberAnimation { duration: root.pressed ? Style.pressMs : Style.feedbackMs; easing.type: Easing.OutCubic }
        }
        ColorFade {
            id: trackFade
            motionEnabled: root.animate && root.tones.motionEnabled
            target: root.displayedChecked ? root.tones.accent : root.tones.muted
            duration: 130
            easingType: Easing.OutCubic
        }
        Rectangle {
            x: root.displayedChecked ? 21 : 3
            y: 3; width: 18; height: 18; radius: 9
            color: root.tones.paper
            Behavior on x {
                enabled: root.animate && root.tones.motionEnabled && !Style.reduced
                NumberAnimation {
                    duration: 165
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Style.feedbackEase
                }
            }
        }
    }
}

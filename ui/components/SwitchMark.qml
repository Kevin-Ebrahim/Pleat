import QtQuick
import ".."

MouseArea {
    id: root
    required property var tones
    required property bool checked
    required property string label
    property bool busy: false
    property bool animate: true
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
        toggled(byPointer)
    }

    HoverGlow {
        id: glow
        targetFace: track
        base: track.base
        paper: root.tones.paper
        hovered: root.enabled && !root.busy && root.containsMouse
        motionEnabled: root.tones.motionEnabled
    }
    FocusRing { tones: root.tones; radius: height / 2 }
    Rectangle {
        id: track
        anchors.centerIn: parent
        width: 42; height: 24; radius: 12
        property color base: root.checked ? root.tones.accent : root.tones.muted
        color: glow.fill
        scale: root.pressed && root.containsMouse && !root.busy && root.tones.motionEnabled && !Style.reduced ? 0.97 : 1
        Behavior on scale {
            enabled: root.tones.motionEnabled && !Style.reduced
            NumberAnimation { duration: root.pressed ? Style.pressMs : Style.feedbackMs; easing.type: Easing.OutCubic }
        }
        Behavior on base {
            enabled: root.animate && root.tones.motionEnabled
            ColorAnimation { duration: 130; easing.type: Easing.OutCubic }
        }
        Rectangle {
            x: root.checked ? 21 : 3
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

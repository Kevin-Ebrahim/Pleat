pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import ".."

Item {
    id: root
    required property bool alternate
    required property bool animate
    required property var choices
    required property string fallback
    required property string family
    required property color tint
    property int size: 18
    property bool buttonIcon: false
    implicitWidth: size
    implicitHeight: size
    readonly property string selected: current.selected
    readonly property Glyph current: second ? b.item as Glyph : a
    property bool second: false
    property bool previous: false

    // Snapshot the confirmed state once all its icon bindings have settled.
    // Continuous readings such as volume changes update the visible layer in place.
    function sync() {
        // Retarget both layers if a keyboard action interrupts a pointer crossfade.
        if (previous !== alternate && current.choices.length && (animate || b.active) && visible
                && (String(current.choices) !== String(choices) || current.fallback !== fallback)) {
            b.active = true
            second = !second
        }
        previous = alternate
        current.choices = choices
        current.fallback = fallback
    }
    Component.onCompleted: sync()
    onChoicesChanged: Qt.callLater(sync)
    onFallbackChanged: Qt.callLater(sync)
    onAlternateChanged: Qt.callLater(sync)

    component Layer: Glyph {
        id: glyph
        anchors.fill: parent
        size: root.size
        family: root.family
        buttonIcon: root.buttonIcon
        tint: root.tint
        choices: []
        visible: opacity > 0
        opacity: root.current === glyph ? 1 : 0
        Behavior on opacity {
            enabled: root.animate
            NumberAnimation {
                id: fade
                duration: 300
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        // Disabling a Behavior does not settle an animation already in flight.
        Connections {
            target: root
            function onAnimateChanged() {
                if (!root.animate && fade.running) fade.complete()
            }
        }
        scale: Style.reduced ? 1 : 0.6 + 0.4 * opacity
        layer.enabled: opacity > 0 && opacity < 1 && !Style.reduced && GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 2
            blur: 1 - glyph.opacity
        }
    }
    Layer { id: a }
    Loader {
        id: b
        anchors.fill: parent
        active: false
        sourceComponent: Layer {}
    }
}

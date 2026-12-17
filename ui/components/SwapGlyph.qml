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
    property real blend: 0

    // Both layers follow one transition. A new player can keep the same
    // symbol, so settle even when no icon change triggers sync().
    onAnimateChanged: if (!animate) {
        fade.stop()
        blend = second ? 1 : 0
    }
    NumberAnimation {
        id: fade
        target: root
        property: "blend"
        duration: 300
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }

    // Snapshot the confirmed state once all its icon bindings have settled.
    // Continuous readings such as volume changes update the visible layer in place.
    function sync() {
        if (previous !== alternate && current.choices.length && animate && visible
                && (String(current.choices) !== String(choices) || current.fallback !== fallback)) {
            b.active = true
            second = !second
            fade.to = second ? 1 : 0
            fade.restart()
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
        opacity: glyph === a ? 1 - root.blend : root.blend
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

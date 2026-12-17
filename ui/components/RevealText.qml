import QtQuick
import ".."

Item {
    id: root
    required property var tones
    property alias text: label.text
    property alias font: label.font
    property alias color: label.color
    property bool revealEnabled: true
    readonly property real overflow: Math.max(0, label.implicitWidth - width)
    readonly property bool canReveal: revealEnabled && tones.motionEnabled && !Style.reduced
    readonly property bool reading: visible && width > 0 && overflow > 0 && hover.hovered
        && canReveal
    implicitHeight: label.implicitHeight
    clip: overflow > 0

    HoverHandler {
        id: hover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }
    onReadingChanged: reset()
    onTextChanged: reset()
    onWidthChanged: reset()
    function reset() {
        reveal.stop()
        offset = 0
        if (reading) reveal.start()
    }
    property real offset: 0
    SequentialAnimation {
        id: reveal
        PauseAnimation { duration: 550 }
        NumberAnimation {
            target: root; property: "offset"
            to: root.overflow
            duration: Math.round(1000 * root.overflow / 32)
        }
    }
    Text {
        id: label
        x: root.offset > 0 && effectiveHorizontalAlignment === Text.AlignRight
            ? root.offset - root.overflow : -root.offset
        width: root.offset > 0 ? implicitWidth : root.width
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        textFormat: Text.PlainText
        maximumLineCount: 1
        elide: Text.ElideRight
    }
}

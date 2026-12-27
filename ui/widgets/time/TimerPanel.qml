pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import "Duration.js" as Duration

Column {
    id: root
    required property var timer
    readonly property var tones: timer.tones
    readonly property bool compact: width < 250
    readonly property int digits: compact ? 29 : 36
    spacing: 14

    component Part: Column {
        id: part
        required property string unit
        required property int factor
        readonly property int value: Math.floor(root.timer.preset / factor) % (factor === 3600 ? 100 : 60)
        width: root.compact ? 50 : 62
        spacing: 2
        Rectangle {
            width: part.width; height: root.digits + 14
            radius: 9
            color: hover.hovered || input.activeFocus ? root.tones.line : "transparent"
            border.color: root.tones.accent
            border.width: input.activeFocus ? root.tones.focusWidth : 0
            HoverHandler { id: hover; cursorShape: Qt.IBeamCursor }
            TextInput {
                id: input
                anchors.fill: parent
                verticalAlignment: TextInput.AlignVCenter
                horizontalAlignment: TextInput.AlignHCenter
                font.family: root.tones.family
                font.pixelSize: root.digits
                font.bold: true
                color: part.value || activeFocus ? root.tones.accent : root.tones.ink
                selectedTextColor: root.tones.paper
                selectionColor: root.tones.accent
                maximumLength: 2
                validator: RegularExpressionValidator {
                    regularExpression: part.factor === 3600 ? /[0-9]{1,2}/ : /[0-5]?[0-9]/
                }
                Accessible.name: part.unit
                activeFocusOnTab: true
                property int original: 0
                Binding on text {
                    when: !input.activeFocus
                    value: Duration.two(part.value)
                    restoreMode: Binding.RestoreNone
                }
                onActiveFocusChanged: if (activeFocus) {
                    original = part.value
                    Qt.callLater(selectAll)
                }
                function set(value) {
                    root.timer.preset += (value - part.value) * part.factor
                }
                onTextEdited: set(Number(text))
                onAccepted: root.forceActiveFocus()
                Keys.onEscapePressed: {
                    set(original)
                    root.forceActiveFocus()
                }
                Keys.onUpPressed: adjust(1)
                Keys.onDownPressed: adjust(-1)
                function adjust(delta) {
                    set(Math.min(part.factor === 3600 ? 99 : 59, Math.max(0, part.value + delta)))
                    text = Duration.two(part.value)
                    selectAll()
                }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: part.unit
            color: root.tones.muted
            font.family: root.tones.family
            font.pixelSize: 12
        }
    }
    component Colon: Text {
        height: root.digits + 14
        // Center the separator on the numerals rather than the lowercase line.
        y: -root.digits * 0.09
        verticalAlignment: Text.AlignVCenter
        text: ":"
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: root.digits
    }
    Row {
        visible: !root.timer.total
        anchors.horizontalCenter: parent.horizontalCenter
        Part { unit: "hrs"; factor: 3600 }
        Colon {}
        Part { unit: "min"; factor: 60 }
        Colon {}
        Part { unit: "sec"; factor: 1 }
    }
    Row {
        visible: !root.timer.total
        width: parent.width
        spacing: 6
        Repeater {
            model: [5, 10, 15, 25]
            PanelButton {
                required property int modelData
                width: (root.width - 18) / 4; height: 34
                label: modelData + "m"
                tones: root.tones
                primary: root.timer.preset === modelData * 60
                glowEnabled: false
                secondary: !primary
                onActivated: {
                    root.forceActiveFocus()
                    root.timer.preset = modelData * 60
                }
            }
        }
    }
    PanelButton {
        visible: !root.timer.total
        width: parent.width; height: 36
        label: "Start"
        tones: root.tones
        enabled: root.timer.preset > 0
        primary: true
        onActivated: {
            root.forceActiveFocus()
            root.timer.start()
        }
    }
    Column {
        width: parent.width
        visible: root.timer.total > 0
        spacing: 5
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            text: root.timer.countdown
            font.family: root.tones.family
            font.pixelSize: root.digits + 2
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 16
            font.bold: true
            color: root.timer.running ? root.tones.accent : root.tones.ink
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            font.family: root.tones.family
            font.pixelSize: 13
            color: root.tones.muted
            text: root.timer.running ? "Ends " + Qt.formatDateTime(new Date(root.timer.deadline),
                root.timer.remaining >= 86400000 ? "ddd HH:mm" : "HH:mm") : "Paused"
        }
    }
    ProgressTrack {
        id: progress
        visible: root.timer.total > 0
        width: parent.width
        height: 7
        readonly property real warmth: root.timer.running ? Math.max(0, 1 - remaining / 60000) : 0
        color: Qt.tint(root.tones.line, Qt.alpha(Style.warm, warmth * 0.18))
        fillColor: root.timer.running ? Qt.tint(root.tones.accent, Qt.alpha(Style.warm, warmth)) : root.tones.muted
        property double now: Date.now()
        readonly property bool animate: visible && root.timer.running && root.tones.motionEnabled && !Style.reduced
        onAnimateChanged: if (animate) now = Date.now()
        readonly property double remaining: animate
            ? Math.min(root.timer.remaining, root.timer.remainingAt(now)) : root.timer.remaining
        value: root.timer.total ? remaining / root.timer.total : 0

        Timer {
            id: sampler
            // Sample every eighth of a pixel. Keep the last minute's colour fade smooth.
            interval: Math.min(root.timer.remaining <= 60000 ? 125 : 500,
                               root.timer.total / (8 * Math.max(1, progress.width)))
            readonly property bool continuous: interval <= 16
            repeat: true
            running: progress.animate && !continuous
            onTriggered: progress.now = Date.now()
        }
        FrameAnimation {
            running: progress.animate && sampler.continuous
            onTriggered: progress.now = Date.now()
        }
    }
    TimeActions {
        visible: root.timer.total > 0
        width: root.width
        counter: root.timer
        secondaryLabel: "Cancel"
        onSecondaryActivated: root.timer.cancel()
    }
    PanelButton {
        visible: root.timer.total > 0
        anchors.horizontalCenter: parent.horizontalCenter
        tones: root.tones
        labelColor: tones.accent
        label: "+1 min"
        onActivated: root.timer.extend()
    }
}

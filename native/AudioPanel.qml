import QtQuick

Rectangle {
    id: root
    required property var spec
    required property real origin
    property bool opened: false
    readonly property alias output: playback
    readonly property alias input: capture
    property real fold: Style.reduced ? 1 : 0
    property real dock: Style.reduced ? 1 : 0
    readonly property real fullWidth: Math.min(322, parent.width - 2 * Style.edge)
    readonly property real fullHeight: capture.y + capture.height + 21
    readonly property real destination: parent.width - Style.edge - fullWidth

    // The outer edge folds before the circle docks. Reverse from the current
    // value if the user changes direction before either animation finishes.
    x: (origin - Style.diameter / 2) * (1 - fold) + destination * fold
    y: Style.top + (Style.diameter + 10) * dock
    width: Style.diameter + (fullWidth - Style.diameter) * fold
    height: Style.diameter + (fullHeight - Style.diameter) * fold
    radius: Math.min(height / 2, 48 - 27 * fold)
    color: Style.paper
    clip: true
    opacity: Style.reduced && !opened ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 180 } }

    states: State {
        name: "open"
        when: root.opened && !Style.reduced
        PropertyChanges { root.fold: 1; root.dock: 1 }
    }
    transitions: [
        Transition {
            to: "open"
            NumberAnimation {
                property: "fold"; duration: 285
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
            }
            NumberAnimation {
                property: "dock"; duration: 215
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.22, 0.75, 0.26, 1, 1, 1]
            }
        },
        Transition {
            from: "open"
            NumberAnimation {
                property: "fold"; duration: 245
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
            }
            NumberAnimation {
                property: "dock"; duration: 260
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.72, 0, 0.6, 1, 1, 1]
            }
        }
    ]

    Item {
        id: content
        width: root.fullWidth - 42
        height: root.fullHeight
        anchors.centerIn: parent
        opacity: Math.max(0, (root.fold - 0.38) / 0.62)
        scale: root.width / root.fullWidth
        visible: opacity > 0
        enabled: root.opened && opacity * root.opacity >= 0.5
        Text {
            y: 14; height: 32
            verticalAlignment: Text.AlignVCenter
            text: "Audio"
            font.family: Style.family
            font.pixelSize: 17
            font.bold: true
            color: Style.ink
        }
        AudioChannel {
            id: playback
            y: 59; width: parent.width
            output: true
            onChoosingChanged: if (choosing) capture.choosing = false
        }
        Rectangle {
            id: divider
            y: playback.y + playback.height + 16
            width: parent.width; height: 1
            color: Style.line
        }
        AudioChannel {
            id: capture
            y: divider.y + 17; width: parent.width
            output: false
            onChoosingChanged: if (choosing) playback.choosing = false
        }
    }

    Glyph {
        anchors.centerIn: parent
        opacity: Math.max(0, 1 - root.fold * 2) * (root.spec.opacity ?? 1)
        icon: root.spec.icon ?? playback.icon
        size: root.spec.size ?? 18
        fallback: playback.muted ? "×" : root.spec.fallback ?? "Vol"
        tint: pointer.containsMouse || playback.muted ? root.spec.active_color ?? Style.accent : root.spec.color ?? Style.ink
    }
    Item {
        width: Style.diameter; height: width
        x: root.width - width - 12 * root.fold
        y: 12 * root.fold
        Glyph {
            anchors.centerIn: parent
            icon: "󰅖"
            fallback: "×"
            opacity: content.opacity
            tint: pointer.containsMouse ? Style.accent : Style.muted
        }
        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) playback.toggleMute()
                else root.opened = !root.opened
            }
            onWheel: wheel => playback.setVolume(playback.level / 100 + wheel.angleDelta.y / 2400)
            Accessible.role: Accessible.Button
            Accessible.name: root.opened ? "Close audio" : "Audio"
            Accessible.onPressAction: root.opened = !root.opened
        }
    }

    onOpenedChanged: {
        if (!opened) {
            playback.choosing = false
            capture.choosing = false
        }
    }
}

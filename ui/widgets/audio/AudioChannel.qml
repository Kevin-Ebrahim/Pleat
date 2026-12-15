pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    property WidgetState widget: null
    property var tones: widget?.tones ?? Style
    required property AudioDevice channel
    readonly property string title: channel.output ? "Output" : "Input"
    readonly property color warning: Style.config.theme.palette.yellow
    implicitHeight: 80

    Rectangle {
        id: mute
        y: 5
        width: 34; height: width; radius: width / 2
        enabled: !!root.channel.audio
        opacity: enabled ? 1 : 0.45
        color: root.channel.muted ? Qt.alpha(root.warning, pointer.containsMouse ? 0.24 : 0.13)
            : pointer.containsMouse ? Qt.alpha(root.tones.ink, 0.22) : root.tones.line
        border.width: enabled && activeFocus ? root.tones.focusWidth : 0
        border.color: root.tones.accent
        scale: pointer.pressed && !Style.reduced && root.tones.motionEnabled ? 0.97 : 1
        Behavior on scale {
            enabled: root.tones.motionEnabled && !Style.reduced
            NumberAnimation { duration: pointer.pressed ? Style.pressMs : Style.feedbackMs; easing.type: Easing.OutCubic }
        }
        Behavior on color { enabled: root.tones.motionEnabled && !Style.reduced && !mute.activeFocus; ColorAnimation { duration: 120 } }
        activeFocusOnTab: true
        Keys.onSpacePressed: root.channel.toggleMute()
        Keys.onReturnPressed: root.channel.toggleMute()
        Keys.onEnterPressed: root.channel.toggleMute()
        Accessible.role: Accessible.Button
        Accessible.name: (root.channel.muted ? "Unmute " : "Mute ") + root.title.toLowerCase()
        Accessible.onPressAction: root.channel.toggleMute()
        Glyph {
            anchors.centerIn: parent
            family: root.tones.family
            icon: root.channel.icon
            fallback: root.channel.muted ? "×" : root.channel.output ? "Vol" : "Mic"
            tint: root.channel.muted ? root.warning : root.tones.ink
        }
        MouseArea {
            id: pointer
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: root.channel.toggleMute()
        }
    }

    Text {
        x: 45; height: 14
        verticalAlignment: Text.AlignVCenter
        text: root.title
        font.family: root.tones.family
        font.pixelSize: 11
        color: root.tones.muted
    }
    AudioSelector {
        widget: root.widget
        x: 41; y: 14
        width: parent.width - 94; height: 30
        tones: root.tones
        channel: root.channel
        Accessible.name: root.title + " device, " + displayText
    }
    Text {
        anchors.right: parent.right
        visible: root.channel.muted
        height: 16
        verticalAlignment: Text.AlignVCenter
        text: "Muted"
        font.family: root.tones.family
        font.pixelSize: 10
        color: root.warning
    }
    Text {
        anchors.right: parent.right
        y: root.channel.muted ? 10 : 14
        height: 30
        verticalAlignment: Text.AlignVCenter
        font.family: root.tones.family
        font.pixelSize: 14
        font.bold: true
        color: root.channel.muted ? root.tones.muted : root.tones.accent
        text: root.channel.audio ? root.channel.level + "%" : "—"
    }

    MouseArea {
        id: track
        anchors.bottom: parent.bottom
        width: parent.width; height: 32
        enabled: !!root.channel.audio
        opacity: enabled ? 1 : 0.45
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        activeFocusOnTab: true
        readonly property int inset: 8
        readonly property real span: width - 2 * inset
        readonly property real pitch: span / bars.count
        readonly property int hot: containsMouse ? Math.floor((mouseX - inset) / pitch) : -1
        readonly property int filled: root.channel.level > 0 ? Math.max(1, Math.round(root.channel.level * bars.count / 100)) : 0
        function seek(x) { root.channel.setVolume((x - inset) / span) }
        function adjust(delta) { root.channel.setVolume((root.channel.level + delta) / 100) }
        onPressed: mouse => { forceActiveFocus(); seek(mouse.x) }
        onPositionChanged: mouse => { if (pressed) seek(mouse.x) }
        onWheel: wheel => { if (wheel.angleDelta.y) adjust(wheel.angleDelta.y / 24) }
        Keys.onRightPressed: adjust(1)
        Keys.onLeftPressed: adjust(-1)
        Keys.onUpPressed: adjust(1)
        Keys.onDownPressed: adjust(-1)
        Accessible.role: Accessible.Slider
        Accessible.name: root.title + " volume"
        Accessible.description: root.channel.level + "%" + (root.channel.muted ? ", muted" : "")
        Accessible.onIncreaseAction: adjust(1)
        Accessible.onDecreaseAction: adjust(-1)

        FocusRing {
            tones: root.tones
            enabled: !track.pressed && !track.containsMouse
            anchors.topMargin: -2
            anchors.bottomMargin: -2
            color: Qt.alpha(root.tones.accent, 0.05)
            radius: 10
        }
        Repeater {
            id: bars
            model: 40
            delegate: Rectangle {
                required property int index
                x: track.inset + (index + 0.5) * track.pitch - width / 2
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(4, track.pitch - 2); height: 7 + index * 0.35
                radius: width / 2
                color: index < track.filled
                    ? (root.channel.muted ? Qt.alpha(root.tones.muted, 0.65) : root.tones.accent)
                    : (track.containsMouse ? Qt.alpha(root.tones.ink, 0.25) : root.tones.line)
                scale: index === track.hot && root.tones.motionEnabled && !Style.reduced ? 1.22 : 1
                Behavior on scale {
                    enabled: root.tones.motionEnabled && !Style.reduced
                    NumberAnimation { duration: 100; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}

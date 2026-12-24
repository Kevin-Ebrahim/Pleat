pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    property WidgetState widget: null
    property var tones: widget?.tones ?? Style
    required property AudioDevice channel
    readonly property bool canAdjust: !!channel.audio && !channel.requestedDevice
    readonly property string title: channel.output ? "Output" : "Input"
    readonly property color warning: Style.warm
    implicitHeight: 80

    PanelButton {
        id: mute
        y: 5
        width: 34; height: width; radius: width / 2
        enabled: root.canAdjust
        tones: root.tones
        label: (root.channel.muted ? "Unmute " : "Mute ") + root.title.toLowerCase()
        labelOpacity: 0
        backgroundColor: root.channel.muted ? Qt.alpha(root.warning, 0.13) : tones.line
        onActivated: byPointer => root.channel.toggleMute(byPointer)
        SwapGlyph {
            anchors.centerIn: parent
            family: root.tones.family
            choices: [root.channel.icon]
            alternate: root.channel.muted
            animate: root.tones.motionEnabled && root.channel.animateMute
            fallback: root.channel.muted ? "×" : root.channel.output ? "Vol" : "Mic"
            tint: root.channel.muted ? root.warning : root.tones.ink
        }
    }

    SelectionLabel {
        id: heading
        x: 45; height: 14
        width: parent.width - x - (muted.visible ? muted.width + 4 : 0)
        verticalAlignment: Text.AlignVCenter
        tones: root.tones
        title: root.title
        rejected: root.channel.routeRejected
        TextMetrics {
            id: fullFailure
            text: root.title + " · Change failed"
            font.family: heading.font.family
            font.pixelSize: heading.minimumPixelSize
        }
        failure: width < fullFailure.advanceWidth ? title + " · Failed" : fullFailure.text
        font.pixelSize: 11
    }
    AudioSelector {
        widget: root.widget
        x: 41; y: 14
        width: parent.width - 94; height: 30
        tones: root.tones
        channel: root.channel
        Accessible.name: root.title + " device, " + displayText
        Accessible.description: heading.rejected ? fullFailure.text : ""
    }
    Text {
        anchors.right: parent.right
        id: muted
        visible: root.channel.muted
        height: 16
        verticalAlignment: Text.AlignVCenter
        text: "Muted"
        font.family: root.tones.family
        font.pixelSize: 10
        color: Style.readable(root.warning, root.tones)
    }
    Text {
        anchors.right: parent.right
        y: 14
        height: 30
        verticalAlignment: Text.AlignVCenter
        font.family: root.tones.family
        font.pixelSize: 14
        font.bold: true
        color: root.channel.muted ? root.tones.muted : root.tones.accent
        text: root.channel.audio ? root.channel.level + "%" : "—"
    }

    SliderInput {
        id: track
        anchors.bottom: parent.bottom
        width: parent.width; height: 32
        enabled: root.canAdjust
        opacity: enabled ? 1 : 0.45
        tones: root.tones
        label: root.title + " volume"
        focusMargin: 2
        readonly property int inset: 8
        readonly property real span: width - 2 * inset
        readonly property real pitch: span / bars.count
        readonly property int hot: containsMouse ? Math.floor((mouseX - inset) / pitch) : -1
        function countFor(percent) { return percent > 0 ? Math.max(1, Math.round(percent * bars.count / 100)) : 0 }
        function volumeAt(x) { return Math.max(0, Math.min(1, (x - inset) / span)) }
        readonly property int filled: countFor(root.channel.level)
        property bool preview: false
        readonly property int target: preview && containsMouse && !pressed && enabled
            ? countFor(Math.round(volumeAt(mouseX) * 100)) : filled
        function seek(x) { root.channel.setVolume(volumeAt(x)) }
        onPressed: mouse => seek(mouse.x)
        onPositionChanged: mouse => {
            preview = !pressed
            if (pressed) seek(mouse.x)
        }
        onScroll: delta => { preview = false; root.channel.adjust(delta / 120) }
        onNudge: steps => { preview = false; root.channel.adjust(steps, 1) }
        Keys.onUpPressed: step(1, 0)
        Keys.onDownPressed: step(-1, 0)
        Accessible.description: root.channel.level + "%" + (root.channel.muted ? ", muted" : "")

        Repeater {
            id: bars
            model: 40
            delegate: Rectangle {
                required property int index
                x: track.inset + (index + 0.5) * track.pitch - width / 2
                anchors.verticalCenter: parent.verticalCenter
                anchors.alignWhenCentered: false
                width: Math.min(4, track.pitch - 2); height: 7 + index * 0.35
                radius: width / 2
                color: {
                    const tint = root.channel.muted ? root.tones.muted : root.tones.accent
                    if (index < track.filled && index < track.target)
                        return root.channel.muted ? Qt.alpha(tint, 0.65) : tint
                    if (index < track.filled || index < track.target) return Qt.alpha(tint, root.channel.muted ? 0.4 : 0.55)
                    return track.containsMouse ? Qt.alpha(root.tones.ink, 0.18) : root.tones.line
                }
                scale: index === track.hot && root.tones.motionEnabled && !Style.reduced ? 1.22 : 1
                Behavior on scale {
                    enabled: root.tones.motionEnabled && !Style.reduced
                    NumberAnimation { duration: Style.feedbackMs; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}

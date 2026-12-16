pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

Item {
    id: root
    required property var media
    readonly property var tones: media.tones
    readonly property MprisPlayer player: media.player
    readonly property var rates: player?.canControl
        ? [0.75, 1, 1.25, 1.5, 2].filter(rate => rate >= player.minRate && rate <= player.maxRate) : []
    property bool remaining: true
    height: media.timed ? 62 : speed.visible || live.visible ? 36 : 12

    function time(seconds) {
        const whole = Math.floor(seconds)
        const hours = Math.floor(whole / 3600)
        const minutes = Math.floor(whole / 60) % 60
        const prefix = hours ? hours + ":" + String(minutes).padStart(2, "0") : minutes
        return prefix + ":" + String(whole % 60).padStart(2, "0")
    }

    // Quickshell extrapolates locally. Sample about every eighth of a pixel
    // during playback without running a frame loop for long recordings.
    Timer {
        interval: Math.max(16, Math.min(250, 125 * root.media.duration /
            Math.max(1, timeline.width * (root.player?.rate ?? 1))))
        repeat: true
        running: root.visible && root.media.timed && root.media.active && !timeline.pressed
        onTriggered: root.player?.positionChanged()
    }
    SliderTrack {
        id: timeline
        width: parent.width
        visible: root.media.timed
        enabled: root.media.seekable
        label: "Playback position"
        tones: root.tones
        thumbSize: 14
        hoverScale: 1.08
        filled: true
        fineControl: true
        animateSeek: false
        readonly property real elapsed: Math.max(0, Math.min(root.media.duration, root.player?.position ?? 0))
        property real preview: -1
        property MprisPlayer origin: null
        property int trackId: -1
        readonly property bool sameTrack: origin === root.player && trackId === root.player?.uniqueId
        fraction: preview >= 0 && sameTrack ? preview : root.media.duration ? elapsed / root.media.duration : 0
        readonly property real seconds: preview >= 0 && sameTrack ? preview * root.media.duration : elapsed
        onSeek: ratio => {
            if (preview < 0) {
                origin = root.player
                trackId = origin.uniqueId
            }
            preview = ratio
        }
        onReleased: {
            if (sameTrack && preview >= 0) root.media.seek(seconds)
            preview = -1
        }
        onCanceled: preview = -1
        onNudge: steps => root.media.seek(elapsed + steps * 5)
        onScroll: delta => root.media.seek(elapsed + delta / 120 * 5)

        readonly property real targetRatio: pressed ? fraction
            : Math.max(0, Math.min(1, (mouseX - thumbSize / 2) / (width - thumbSize)))
        readonly property real targetX: thumbSize / 2 + targetRatio * (width - thumbSize)
        Rectangle {
            visible: timeline.containsMouse && !timeline.pressed
            x: timeline.targetX - 1
            anchors.verticalCenter: parent.verticalCenter
            width: 2; height: 11; radius: 1
            color: root.tones.ink
        }
        Rectangle {
            visible: timeline.enabled && (timeline.pressed || timeline.containsMouse)
            x: Math.max(0, Math.min(parent.width - width, timeline.targetX - width / 2))
            y: -15
            width: stamp.implicitWidth + 16; height: 26; radius: 7
            color: Qt.tint(root.tones.paper, Qt.alpha(root.tones.ink, 0.12))
            Text {
                id: stamp
                anchors.centerIn: parent
                font.family: root.tones.family
                font.pixelSize: 12
                color: root.tones.ink
                text: root.time(timeline.targetRatio * root.media.duration)
            }
        }
    }
    Text {
        visible: root.media.timed
        y: 31; height: 26
        verticalAlignment: Text.AlignVCenter
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
        text: root.time(timeline.seconds)
    }
    PanelButton {
        anchors.right: parent.right; anchors.rightMargin: -7
        y: 31; height: 26
        width: implicitWidth - 6
        visible: root.media.timed
        tones: root.tones
        labelColor: root.tones.muted
        Accessible.name: root.remaining ? "Show total duration" : "Show remaining time"
        label: root.remaining ? "−" + root.time(Math.ceil(root.media.duration - timeline.seconds))
                              : root.time(root.media.duration)
        onActivated: root.remaining = !root.remaining
    }
    Text {
        id: live
        visible: !root.media.duration && /^live($|\s*[:·-])/i.test(root.media.track)
        anchors.horizontalCenter: speed.visible ? undefined : parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        text: "● LIVE"
        color: root.tones.accent
        font.family: root.tones.family
        font.pixelSize: 12
    }
    PanelSelector {
        id: speed
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.media.timed ? 31 : 5
        height: 26; width: 58
        visible: root.rates.length > 1
        enabled: visible
        tones: root.tones
        model: root.rates
        selectedIndex: root.rates.indexOf(root.player?.rate)
        showIndicator: false
        menuWidth: 116
        maxVisibleOptions: 5
        displayText: (root.player?.rate ?? 1) + "×"
        Accessible.name: "Playback speed, " + displayText
        describe: rate => ({label: rate + "×", icon: "󰓅", fallback: "×"})
        contentItem: Text {
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
            font.family: root.tones.family
            font.pixelSize: 12
            color: speed.hovered || speed.down ? root.tones.accent : root.tones.muted
            HoverFade on color { enabled: root.tones.motionEnabled && !speed.visualFocus }
            text: speed.displayText
        }
        onActivated: index => { if (enabled && root.rates[index]) root.player.rate = root.rates[index] }
    }
}

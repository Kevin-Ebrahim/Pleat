pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

SliderTrack {
    id: bar
    required property var media
    required property int sampleInterval
    readonly property MprisPlayer player: media.player
    readonly property real elapsed: Math.max(0, Math.min(media.duration, player?.position ?? 0))
    property real preview: -1
    property real startFraction: 0
    property MprisPlayer origin: null
    property int trackId: -1
    readonly property bool previewing: preview >= 0 && origin === player && trackId === player?.uniqueId
    readonly property real seconds: previewing ? preview * media.duration : elapsed

    visible: media.timed
    enabled: media.seekable
    label: "Playback position"
    tones: media.tones
    filled: true
    fraction: previewing ? preview : media.duration ? elapsed / media.duration : 0

    Rectangle {
        visible: bar.previewing && Math.abs(bar.fraction - bar.startFraction) * (bar.width - bar.thumbSize) > bar.thumbSize / 2
        x: (bar.thumbSize - width) / 2 + bar.startFraction * (bar.width - bar.thumbSize)
        anchors.verticalCenter: parent.verticalCenter
        width: 2; height: bar.thumbSize; radius: 1
        color: Qt.alpha(bar.tones.ink, 0.65)
    }

    // Quickshell extrapolates locally. Only sample while playback moves the thumb.
    Timer {
        interval: bar.sampleInterval
        repeat: true
        running: bar.visible && bar.media.active && !bar.pressed
        onTriggered: bar.player?.positionChanged()
    }

    // Commit once, and never apply an old drag to a new track.
    onSeek: ratio => {
        if (preview < 0) {
            startFraction = fraction
            origin = player
            trackId = origin.uniqueId
        }
        preview = ratio
    }
    onReleased: {
        if (previewing) media.seek(seconds)
        preview = -1
    }
    onCanceled: preview = -1
    onNudge: steps => media.seek(elapsed + steps * 5)
    onScroll: delta => media.seek(elapsed + delta / 120 * 5)
}

pragma ComponentBehavior: Bound
import QtQuick
import QtMultimedia

// Loaded only for video files. Other widgets don't require Qt Multimedia.
VideoOutput {
    id: root
    property url source
    readonly property bool ready: player.mediaStatus !== MediaPlayer.LoadingMedia && player.mediaStatus !== MediaPlayer.NoMedia
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property bool failed: player.error !== MediaPlayer.NoError
    readonly property int position: player.position
    readonly property int duration: player.duration
    function toggle() {
        if (playing) player.pause()
        else player.play()
    }
    fillMode: VideoOutput.PreserveAspectFit
    MediaPlayer {
        id: player
        source: root.source
        videoOutput: root
        audioOutput: sound
        autoPlay: true
    }
    AudioOutput { id: sound }
}

pragma ComponentBehavior: Bound
import QtQuick
import QtMultimedia

// Loaded only for video files. Other widgets don't require Qt Multimedia.
VideoOutput {
    id: root
    property url source
    property bool interactive: false
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    readonly property bool failed: player.error !== MediaPlayer.NoError
    readonly property int duration: player.duration
    readonly property int position: player.position
    function toggle() {
        if (playing) player.pause()
        else player.play()
    }
    fillMode: interactive ? VideoOutput.PreserveAspectFit : VideoOutput.PreserveAspectCrop
    MediaPlayer {
        id: player
        source: root.source
        videoOutput: root
        audioOutput: root.interactive ? sound : null
        onMediaStatusChanged: if (mediaStatus === MediaPlayer.LoadedMedia) pause()
    }
    AudioOutput { id: sound }
}

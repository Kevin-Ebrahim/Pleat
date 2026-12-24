pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."
import Quickshell.Services.Mpris
import "MediaText.js" as MediaText

WidgetState {
    id: root
    readonly property var players: Mpris.players.values
    readonly property MprisPlayer playing: players.find(p => p.isPlaying) ?? null
    property MprisPlayer recent: null
    property MprisPlayer pinned: null
    // Keep the same player after pausing, so a second click resumes it.
    onPlayingChanged: if (playing) recent = playing
    onPlayersChanged: {
        if (!players.includes(pinned)) pinned = null
        if (!players.includes(recent)) recent = null
    }
    readonly property MprisPlayer player: pinned ?? playing
        ?? (recent?.playbackState === MprisPlaybackState.Paused ? recent : null)
        ?? players.find(p => p.playbackState === MprisPlaybackState.Paused) ?? players[0] ?? null

    readonly property SonoraQueue queue: SonoraQueue {
        player: root.sonora ? root.player : null
    }

    // Sonora can emit both old and new values for an MPRIS property write,
    // in either order. Its native commands emit one confirmed change.
    component PlaybackMode: QtObject {
        id: mode
        required property int actual
        required property string command
        required property var values
        signal setMpris(int value)
        property int requested: -1
        property int sent: -1
        readonly property int value: requested < 0 ? actual : requested

        function request(next) {
            requested = next
            timeout.restart()
            if (!root.sonora || !write.running) apply()
        }
        function apply() {
            if (requested < 0) return
            if (!root.sonora) {
                setMpris(requested)
                return
            }
            sent = requested
            write.command = ["timeout", "-k", "1", "2", "sonora", command, values[requested]]
            write.running = true
        }
        function reset() {
            requested = sent = -1
            timeout.stop()
        }
        onActualChanged: if ((!root.sonora || !write.running) && actual === requested) reset()
        readonly property Timer timeout: Timer {
            interval: root.requestTimeoutMs
            onTriggered: mode.reset()
        }
        readonly property Process write: Process {
            onExited: code => {
                if (mode.requested < 0 || !root.sonora) return
                // A second press supersedes the in-flight command.
                if (mode.sent !== mode.requested) mode.apply()
                else if (code !== 0) mode.setMpris(mode.sent)
                else if (mode.actual === mode.sent) mode.reset()
            }
        }
    }
    readonly property bool sonora: player?.dbusName === "org.mpris.MediaPlayer2.sonora"
    readonly property PlaybackMode shuffleMode: PlaybackMode {
        actual: root.player?.shuffle ? 1 : 0
        command: "shuffle"
        values: ["off", "on"]
        onSetMpris: value => { if (root.player?.shuffleSupported) root.player.shuffle = !!value }
    }
    readonly property PlaybackMode repeatMode: PlaybackMode {
        actual: root.player?.loopState ?? MprisLoopState.None
        command: "repeat"
        values: ({[MprisLoopState.None]: "off", [MprisLoopState.Playlist]: "all", [MprisLoopState.Track]: "one"})
        onSetMpris: value => { if (root.player?.loopSupported) root.player.loopState = value }
    }

    function formatTime(seconds) {
        const whole = Math.floor(seconds)
        const hours = Math.floor(whole / 3600)
        const minutes = Math.floor(whole / 60) % 60
        const prefix = hours ? hours + ":" + String(minutes).padStart(2, "0") : minutes
        return prefix + ":" + String(whole % 60).padStart(2, "0")
    }

    function nameOf(item) {
        return MediaText.clean(item?.identity) || MediaText.clean(item?.desktopEntry)
            || item?.dbusName.split(".").pop() || ""
    }

    function titleOf(item) {
        const title = MediaText.clean(item?.trackTitle)
        if (title) return title
        // Some players supply only a file URL for untagged tracks.
        const url = item?.metadata["xesam:url"]
        if (typeof url !== "string" || !url.startsWith("file:///")) return ""
        const name = url.split(/[?#]/)[0].split("/").pop()
        try { return MediaText.clean(decodeURIComponent(name).split("/").pop()) }
        catch (error) { return MediaText.clean(name) }
    }

    readonly property string playerName: nameOf(player)
    readonly property string track: titleOf(player)
    readonly property string artUrl: {
        const url = player?.trackArtUrl ?? ""
        return /^(file:\/\/\/|https:\/\/)/i.test(url) ? url : ""
    }
    readonly property real duration: player?.lengthSupported && player.length > 0 ? player.length : 0
    readonly property bool timed: duration > 0 && !!player?.positionSupported
    readonly property bool seekable: timed && player.canSeek && player.playbackState !== MprisPlaybackState.Stopped
    function seek(seconds) {
        if (seekable && Number.isFinite(seconds))
            player.position = Math.max(0, Math.min(duration, Math.round(seconds * 1000) / 1000))
    }

    available: !!player
    readonly property int playbackState: player?.playbackState ?? MprisPlaybackState.Stopped
    active: playbackState === MprisPlaybackState.Playing
    readonly property string playbackLabel: active ? "Playing"
        : playbackState === MprisPlaybackState.Paused ? "Paused" : "Stopped"
    activityIndicator: Component { MediaWave { media: root; artUrl: root.artUrl } }
    activityShortcut: ActivityShortcut {
        label: root.displayedPlaying ? "Pause" : "Play"
        icon: root.displayedPlaying ? "󰏤" : "󰐊"
        fallback: root.displayedPlaying ? "Ⅱ" : "▶"
        enabled: !!root.player?.canTogglePlaying
        onActivated: byPointer => root.togglePlayback(byPointer, true)
    }
    property MprisPlayer pausedHere: null
    // Read one state throughout so resuming never vacates the activity slot.
    activityActive: playbackState === MprisPlaybackState.Playing
        || (player === pausedHere && playbackState === MprisPlaybackState.Paused)

    // MPRIS can silently ignore a request. Expire it so a later external
    // change doesn't inherit the click or retain the island shortcut.
    readonly property int requestTimeoutMs: 3000
    property var requestedPlaying: null
    readonly property bool displayedPlaying: requestedPlaying ?? active
    property bool pointerPlayback: false
    readonly property bool animatePlayback: tones.motionEnabled && pointerPlayback
    readonly property Timer playbackTimeout: Timer {
        interval: root.requestTimeoutMs
        onTriggered: {
            root.requestedPlaying = null
            if (root.active) root.pausedHere = null
        }
    }
    onPlayerChanged: {
        shuffleMode.reset()
        repeatMode.reset()
        pointerPlayback = false
        requestedPlaying = null
        pausedHere = null
        playbackTimeout.stop()
    }
    onPlaybackStateChanged: {
        if (requestedPlaying === null || playbackState === MprisPlaybackState.Stopped)
            pointerPlayback = false
        const playingNow = playbackState === MprisPlaybackState.Playing
        if (requestedPlaying !== null && playbackState !== MprisPlaybackState.Stopped && requestedPlaying !== playingNow) {
            // The first reply arrived after the user reversed the request.
            Qt.callLater(applyPlayback)
        } else {
            requestedPlaying = null
            playbackTimeout.stop()
        }
        if (playbackState !== MprisPlaybackState.Paused && requestedPlaying !== false) pausedHere = null
    }
    function togglePlayback(byPointer, compact = false) {
        if (!player?.canTogglePlaying) return
        const play = !displayedPlaying
        if (play ? !player.canPlay : !player.canPause) return
        if (!play) pausedHere = compact ? player : null
        pointerPlayback = byPointer
        requestedPlaying = play
        playbackTimeout.restart()
        applyPlayback()
    }
    function applyPlayback() {
        if (requestedPlaying !== null && requestedPlaying !== active && player?.canTogglePlaying)
            player.togglePlaying()
    }
    symbol: "󰎆"
    suffix: spec.show_label ? track || playerName : ""
    onActionRequested: byPointer => togglePlayback(byPointer)
    data: ({
        player: playerName, players: players.length, playing: active,
        title: track, artist: MediaText.clean(player?.trackArtist),
        album: MediaText.clean(player?.trackAlbum), canSeek: seekable
    })
    panel: Component { MediaPanel { media: root } }
    compactPanel: Component { IslandPlayer { media: root } }
}

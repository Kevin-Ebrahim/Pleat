pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import Quickshell.Services.Mpris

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

    function nameOf(item) {
        return item?.identity || item?.desktopEntry || item?.dbusName.split(".").pop() || ""
    }

    function titleOf(item) {
        const title = item?.trackTitle.trim()
        if (title) return title
        // Some players supply only a file URL for untagged tracks.
        const url = item?.metadata["xesam:url"]
        if (typeof url !== "string" || !url.startsWith("file:///")) return ""
        const name = url.split(/[?#]/)[0].split("/").pop()
        try { return decodeURIComponent(name).split("/").pop() }
        catch (error) { return name }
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
    active: !!player?.isPlaying
    activityIndicator: Component { MediaWave { media: root } }
    activityShortcut: ActivityShortcut {
        label: root.active ? "Pause" : "Play"
        icon: root.active ? "󰏤" : "󰐊"
        fallback: root.active ? "Ⅱ" : "▶"
        enabled: !!root.player?.canTogglePlaying
        onActivated: root.toggleCompact()
    }
    property MprisPlayer pausedHere: null
    activityActive: active || (player === pausedHere && player?.playbackState === MprisPlaybackState.Paused)
    readonly property Connections pauseWatch: Connections {
        target: root.pausedHere
        function onPlaybackStateChanged() {
            if (root.pausedHere?.playbackState === MprisPlaybackState.Stopped) root.pausedHere = null
        }
    }
    onPlayerChanged: pausedHere = null
    onActiveChanged: if (active) pausedHere = null
    function toggleCompact() {
        if (!player?.canTogglePlaying) return
        if (active) pausedHere = player
        trigger()
    }
    symbol: "󰎆"
    suffix: spec.show_label ? track || playerName : ""
    onTrigger: if (player?.canTogglePlaying) player.togglePlaying()
    data: ({
        player: playerName, players: players.length, playing: active,
        title: track, artist: player?.trackArtist ?? "",
        album: player?.trackAlbum ?? "", canSeek: seekable
    })
    panel: Component { MediaPanel { media: root } }
    compactPanel: Component { IslandPlayer { media: root } }
}

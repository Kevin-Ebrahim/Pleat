pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

PanelSelector {
    id: players
    required property var media
    property bool island: false
    readonly property bool truncated: source.truncated
    signal switched(bool byPointer)
    implicitWidth: source.implicitWidth + 16 + (enabled ? 19 : 0)
    enabled: players.media.players.length > 1 || !!players.media.pinned
    tones: players.media.tones
    Accessible.name: "Choose player, " + displayText
    displayText: players.media.playerName
    alignRight: !island
    tintSelection: true
    inlineReveal: true
    optionHeight: 46
    maxVisibleOptions: 4.5
    menuWidth: Math.min(popupPage?.width ?? parent.width, 264)
    menuOffset: (menuWidth - width) / 2
    // A newly discovered app must not reset the highlighted row mid-selection.
    readonly property var sources: [{player: null}, ...media.players.map(p => ({player: p}))]
    Binding on model {
        when: !players.popup.visible
        value: players.sources
        restoreMode: Binding.RestoreNone
    }
    onSourcesChanged: {
        if (popup.visible && model.slice(1).some(row => !media.players.includes(row.player))) popup.close()
    }
    // ComboBox resets its current index when the list of sources changes.
    currentIndex: model ? selectedIndex : -1
    selectedIndex: players.media.pinned ? model.findIndex(o => o.player === players.media.pinned) : 0
    describe: option => {
        const p = option.player
        if (!p) return {label: "Automatic", subtitle: "Follow the active player", icon: "󰁨", fallback: "A"}
        const name = players.media.nameOf(p)
        return {
            label: name, subtitle: players.media.titleOf(p) || (p.playbackState === MprisPlaybackState.Stopped ? "Stopped" : ""),
            icon: "app:" + (p.desktopEntry || name.toLowerCase()), fallback: "♪",
            statusIcon: p.isPlaying ? "󰐊" : p.playbackState === MprisPlaybackState.Paused ? "󰏤" : "",
            statusFallback: p.isPlaying ? "▶" : "Ⅱ"
        }
    }
    contentItem: Item {
        implicitWidth: source.implicitWidth
        implicitHeight: source.implicitHeight
        TextMetrics { id: ellipsis; font: source.font; text: "…" }
        Text {
            id: source
            anchors.fill: parent
            visible: !players.island || !truncated || paintedWidth > Math.ceil(ellipsis.advanceWidth)
            text: players.displayText
            leftPadding: players.island ? 24 : 0
            textFormat: Text.PlainText
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: players.island ? Text.AlignLeft : Text.AlignRight
            rightPadding: 4
            elide: Text.ElideRight
            font.family: players.media.tones.family
            font.pixelSize: 13
            color: players.enabled ? players.media.tones.accent : players.media.tones.muted
        }
        Glyph {
            visible: players.island
            x: source.visible ? 0 : (parent.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            family: players.tones.family
            icon: "app:" + (players.media.player?.desktopEntry || players.displayText.toLowerCase())
            fallback: "♪"
            size: 16
            tint: players.tones.accent
        }
    }
    PanelHint {
        tones: players.tones
        label: players.displayText
        requested: players.enabled && players.truncated && (players.hovered || players.visualFocus) && !players.down
    }
    Keys.onReleased: event => {
        if (event.key === Qt.Key_Return && !popup.visible) {
            event.accepted = true
            popup.open()
        }
    }
    onActivated: index => {
        if (pointerDismissal) popupPage?.host.forceActiveFocus()
        const previous = players.media.player
        players.media.pinned = model[index]?.player ?? null
        if (previous !== players.media.player) players.switched(pointerDismissal)
    }
}

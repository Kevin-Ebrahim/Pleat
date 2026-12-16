pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

Column {
    id: root
    required property var media
    readonly property var tones: media.tones
    readonly property MprisPlayer player: media.player

    readonly property Component panelHeader: Component {
        Item {
            Text {
                id: heading
                width: Math.max(0, players.x - 6); height: parent.height
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: root.media.title
                textFormat: Text.PlainText
                font.family: root.tones.family
                font.pixelSize: 17
                font.bold: true
                color: root.tones.ink
            }
            PanelSelector {
                id: players
                anchors.right: parent.right
                width: Math.min(parent.width - Math.min(parent.width * 0.42, heading.implicitWidth + 8),
                                source.implicitWidth + 16 + (enabled ? 19 : 0))
                height: parent.height
                enabled: root.media.players.length > 1 || !!root.media.pinned
                tones: root.tones
                Accessible.name: "Choose player, " + displayText
                displayText: root.media.playerName
                alignRight: true
                tintSelection: true
                optionHeight: 46
                maxVisibleOptions: 4.5
                menuWidth: Math.min(parent.width, 264)
                // Keep the model stable when a title changes under the pointer.
                model: [{player: null}, ...root.media.players.map(p => ({player: p}))]
                selectedIndex: root.media.pinned ? model.findIndex(o => o.player === root.media.pinned) : 0
                describe: option => {
                    const p = option.player
                    if (!p) return {label: "Automatic", icon: "󰁨", fallback: "A"}
                    const name = root.media.nameOf(p)
                    return {
                        label: name, subtitle: root.media.titleOf(p),
                        icon: "app:" + (p.desktopEntry || name.toLowerCase()), fallback: "♪",
                        statusIcon: p.isPlaying ? "󰐊" : p.playbackState === MprisPlaybackState.Paused ? "󰏤" : "",
                        statusFallback: p.isPlaying ? "▶" : "Ⅱ"
                    }
                }
                contentItem: Text {
                    id: source
                    text: players.displayText
                    textFormat: Text.PlainText
                    verticalAlignment: Text.AlignVCenter
                    horizontalAlignment: Text.AlignRight
                    rightPadding: 4
                    elide: Text.ElideRight
                    font.family: root.tones.family
                    font.pixelSize: 13
                    color: players.enabled ? root.tones.accent : root.tones.muted
                }
                onActivated: index => {
                    const previous = root.player
                    root.media.pinned = model[index]?.player ?? null
                    if (previous !== root.player) details.expectTrack(pointerDismissal)
                }
            }
        }
    }

    MediaDetails {
        id: details
        width: parent.width
        media: root.media
        animate: root.tones.motionEnabled && !Style.reduced
    }
    MediaTimeline {
        width: parent.width
        media: root.media
        z: 1
    }

    Item {
        width: parent.width; height: 54
        MediaTransport {
            anchors.centerIn: parent
            media: root.media
            onTrackRequested: byPointer => details.expectTrack(byPointer)
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

Column {
    id: root
    required property var media
    readonly property var tones: media.tones
    readonly property MprisPlayer player: media.player
    readonly property bool animate: tones.motionEnabled && !Style.reduced
    readonly property bool navigation: !!player?.canGoPrevious || !!player?.canGoNext
    readonly property bool jumps: !navigation && media.seekable
    readonly property bool shuffle: !!player?.canControl && player.shuffleSupported
    readonly property bool loop: !!player?.canControl && player.loopSupported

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
        animate: root.animate
    }
    MediaTimeline {
        width: parent.width
        media: root.media
        z: 1
    }

    component Transport: PanelButton {
        id: button
        required property string symbol
        required property string fallback
        property bool selected: false
        property int jump: 0
        tones: root.tones
        labelOpacity: 0
        opacity: enabled ? 1 : primary ? 0.45 : 0
        function requestTint() {
            if (pointerActivation) tintRequest.restart()
            else tintRequest.stop()
        }
        Timer { id: tintRequest; interval: root.media.requestTimeoutMs }
        width: primary ? 46 : Math.min(38, (root.width - 54) / 4)
        height: width; radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        SwapGlyph {
            alternate: button.primary && root.media.active
            animate: button.primary && root.media.animatePlayback
            anchors.centerIn: parent
            buttonIcon: true
            visible: !button.jump
            family: root.tones.family
            choices: [button.symbol]
            fallback: button.fallback
            tint: button.primary ? root.tones.paper : button.selected ? root.tones.accent : root.tones.ink
            Behavior on tint {
                enabled: root.animate && tintRequest.running
                ColorAnimation {
                    duration: 120
                    onRunningChanged: if (running) tintRequest.stop()
                }
            }
            size: button.primary ? 24 : 20
        }
        Canvas {
            anchors.centerIn: parent
            width: 28; height: 28
            visible: !!button.jump
            readonly property color ink: root.tones.ink
            onInkChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d")
                ctx.reset()
                ctx.strokeStyle = ink
                ctx.lineWidth = 1.65
                ctx.lineCap = "round"
                ctx.lineJoin = "round"
                ctx.translate(14, 15)
                ctx.scale(button.jump < 0 ? -1 : 1, 1)
                ctx.beginPath()
                ctx.arc(0, 0, 10, -0.65, 1.5 * Math.PI)
                ctx.lineTo(3, -10)
                ctx.moveTo(0, -13)
                ctx.lineTo(3, -10)
                ctx.lineTo(0, -7)
                ctx.stroke()
            }
            Text {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 1
                text: "10"
                font.family: root.tones.family
                font.pixelSize: 10
                font.bold: true
                color: root.tones.ink
            }
        }
    }

    Item {
        width: parent.width; height: 54
        Row {
            anchors.centerIn: parent
            height: 46
            spacing: Math.max(2, Math.min(12, (root.width - 46 - 4 * back.width) / 4))
            Transport {
                visible: root.shuffle || root.loop
                enabled: root.shuffle
                label: "Shuffle"
                selected: !!root.player?.shuffle
                Accessible.checkable: true
                Accessible.checked: selected
                symbol: "󰒟"; fallback: "⇄"
                onActivated: {
                    if (!root.shuffle) return
                    requestTint()
                    root.player.shuffle = !selected
                }
            }
            Transport {
                id: back
                visible: root.jumps || root.navigation
                enabled: root.jumps || !!root.player?.canGoPrevious
                jump: root.jumps ? -10 : 0
                label: jump ? "Back 10 seconds" : "Previous track"
                symbol: "󰒮"; fallback: "|◀"
                onActivated: {
                    if (jump) root.media.seek(root.player.position + jump)
                    else if (enabled) {
                        details.expectTrack(pointerActivation)
                        root.player.previous()
                    }
                }
            }
            Transport {
                primary: true
                label: root.media.active ? "Pause" : "Play"
                symbol: root.media.active ? "󰏤" : "󰐊"
                fallback: root.media.active ? "Ⅱ" : "▶"
                enabled: !!root.player?.canTogglePlaying
                onActivated: root.media.togglePlayback(pointerActivation)
            }
            Transport {
                visible: root.jumps || root.navigation
                enabled: root.jumps || !!root.player?.canGoNext
                jump: root.jumps ? 10 : 0
                label: jump ? "Forward 10 seconds" : "Next track"
                symbol: "󰒭"; fallback: "▶|"
                onActivated: {
                    if (jump) root.media.seek(root.player.position + jump)
                    else if (enabled) {
                        details.expectTrack(pointerActivation)
                        root.player.next()
                    }
                }
            }
            Transport {
                visible: root.shuffle || root.loop
                enabled: root.loop
                readonly property int mode: root.player?.loopState ?? MprisLoopState.None
                selected: mode !== MprisLoopState.None
                label: mode === MprisLoopState.Track ? "Repeat one" : selected ? "Repeat all" : "Repeat off"
                symbol: mode === MprisLoopState.Track ? "󰑘" : "󰑖"
                fallback: mode === MprisLoopState.Track ? "↻1" : "↻"
                onActivated: {
                    if (!root.loop) return
                    requestTint()
                    root.player.loopState = mode === MprisLoopState.None ? MprisLoopState.Playlist
                        : mode === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                }
            }
        }
    }
}

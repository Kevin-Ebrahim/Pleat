pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris
import "../.."

Row {
    id: root
    required property var media
    property bool compact: false
    property bool showPrevious: true
    signal trackRequested(bool byPointer)
    readonly property MprisPlayer player: media.player
    readonly property bool navigation: !!player?.canGoPrevious || !!player?.canGoNext
    readonly property bool jumps: !compact && !navigation && media.seekable
    readonly property bool shuffle: !compact && !!player?.canControl && player.shuffleSupported
    readonly property bool loop: !compact && !!player?.canControl && player.loopSupported

    // Reserve both sides of Play so the centre stays put as capabilities change.
    height: compact ? 38 : 46
    readonly property real sideSize: compact ? 32 : Math.min(38, (parent.width - height - 8) / 4)
    spacing: compact ? 10 : Math.max(2, Math.min(12, (parent.width - height) / 4 - sideSize))

    component TransportButton: PanelButton {
        id: button
        required property string symbol
        required property string fallback
        property int iconSize: primary ? 24 : 20
        tones: root.media.tones
        labelOpacity: 0
        opacity: enabled ? 1 : primary || root.compact ? 0.45 : 0
        width: primary ? root.height : root.sideSize
        height: width
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        SwapGlyph {
            anchors.centerIn: parent
            visible: !!button.symbol
            buttonIcon: true
            alternate: button.primary && root.media.displayedPlaying
            animate: button.primary && root.media.animatePlayback
            family: button.tones.family
            choices: [button.symbol]
            fallback: button.fallback
            tint: button.labelColor
            size: button.iconSize
        }
    }

    component TrackButton: TransportButton {
        id: track
        required property bool forward
        iconSize: root.compact ? 21 : 28
        visible: (forward || root.showPrevious) && (root.compact || root.jumps || root.navigation)
        enabled: root.jumps || (forward ? !!root.player?.canGoNext : !!root.player?.canGoPrevious)
        label: root.jumps ? (forward ? "Forward 10 seconds" : "Back 10 seconds")
                         : (forward ? "Next track" : "Previous track")
        symbol: root.jumps ? "" : forward ? "󰒭" : "󰒮"
        fallback: forward ? "▶|" : "|◀"
        onActivated: {
            if (!enabled) return
            if (root.jumps) {
                root.media.seek(root.player.position + (forward ? 10 : -10))
                return
            }
            root.trackRequested(pointerActivation)
            if (forward) root.player.next()
            else root.player.previous()
        }
        Loader {
            anchors.centerIn: parent
            active: root.jumps
            sourceComponent: Canvas {
                width: 28; height: 28
                readonly property color ink: track.tones.ink
                onInkChanged: requestPaint()
                onPaint: {
                    const ctx = getContext("2d")
                    ctx.reset()
                    ctx.strokeStyle = ink
                    ctx.lineWidth = 1.65
                    ctx.lineCap = "round"
                    ctx.lineJoin = "round"
                    ctx.translate(14, 15)
                    ctx.scale(track.forward ? 1 : -1, 1)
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
                    font.family: track.tones.family
                    font.pixelSize: 10
                    font.bold: true
                    color: track.tones.ink
                }
            }
        }
    }

    component ModeButton: TransportButton {
        id: modeButton
        required property bool selected
        labelColor: selected ? tones.accent : tones.ink
        backgroundColor: selected ? Qt.alpha(tones.accent, 0.14) : "transparent"
        Accessible.checkable: true
        Accessible.checked: selected
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            width: 4; height: width; radius: 2
            color: modeButton.tones.accent
            visible: modeButton.selected
        }
    }

    component ModeSlot: Loader {
        anchors.verticalCenter: parent.verticalCenter
        active: root.shuffle || root.loop
        visible: active
    }

    ModeSlot {
        sourceComponent: ModeButton {
            enabled: root.shuffle
            label: "Shuffle"
            selected: !!root.media.shuffleMode.value
            symbol: "󰒟"; fallback: "⇄"
            onActivated: if (enabled) root.media.shuffleMode.request(selected ? 0 : 1)
        }
    }
    TrackButton { forward: false }
    TransportButton {
        primary: true
        label: root.media.activityShortcut.label
        symbol: root.media.activityShortcut.icon
        fallback: root.media.activityShortcut.fallback
        enabled: !!root.player?.canTogglePlaying
        onActivated: root.media.togglePlayback(pointerActivation)
    }
    TrackButton { forward: true }
    ModeSlot {
        sourceComponent: ModeButton {
            id: repeatButton
            enabled: root.loop
            readonly property int mode: root.media.repeatMode.value
            selected: mode !== MprisLoopState.None
            label: mode === MprisLoopState.Track ? "Repeat one" : selected ? "Repeat all" : "Repeat off"
            iconSize: 25
            symbol: "󰑖"; fallback: "↻"
            Text {
                anchors.centerIn: parent
                text: "1"
                font.family: repeatButton.tones.family
                font.pixelSize: 9
                font.bold: true
                color: repeatButton.labelColor
                opacity: repeatButton.mode === MprisLoopState.Track ? 1 : 0
                HoverFade on opacity {
                    enabled: repeatButton.tones.motionEnabled && repeatButton.pointerActivation
                    duration: Style.feedbackMs
                }
            }
            onActivated: if (enabled) root.media.repeatMode.request(
                mode === MprisLoopState.None ? MprisLoopState.Playlist
                : mode === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None)
        }
    }
}

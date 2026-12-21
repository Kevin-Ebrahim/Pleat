pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell.Services.Mpris
import "../.."

Row {
    id: root
    required property var media
    property bool compact: false
    property bool showTrackButtons: true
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
        tones: root.media.tones
        labelOpacity: 0
        opacity: enabled ? 1 : primary || root.compact ? 0.45 : 0
        width: primary ? root.height : root.sideSize
        height: width
        radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
    }

    component GlyphButton: TransportButton {
        id: button
        required property int iconSize
        required property string symbol
        required property string fallback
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

    component TrackButton: GlyphButton {
        id: track
        required property bool forward
        iconSize: root.compact ? 21 : 28
        visible: root.showTrackButtons && (root.compact || root.jumps || root.navigation)
        enabled: root.jumps || (forward ? !!root.player?.canGoNext : !!root.player?.canGoPrevious)
        label: root.jumps ? (forward ? "Forward 10 seconds" : "Back 10 seconds")
                         : (forward ? "Next track" : "Previous track")
        symbol: root.jumps ? "" : forward ? "󰒭" : "󰒮"
        fallback: forward ? "▶|" : "|◀"
        onActivated: byPointer => {
            if (!enabled) return
            if (root.jumps) {
                root.media.seek(root.player.position + (forward ? 10 : -10))
                return
            }
            root.trackRequested(byPointer)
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

    // Both mode icons use the same 24-unit grid, independent of the theme font.
    component ModeIcon: Shape {
        id: icon
        required property string path
        required property real weight
        required property color tint
        anchors.centerIn: parent
        width: 24; height: 24
        scale: 22 / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeColor: icon.tint
            strokeWidth: icon.weight
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.path }
        }
    }

    component ModeButton: TransportButton {
        id: modeButton
        required property bool selected
        property bool animate: false
        signal requested()
        onActivated: byPointer => {
            if (!enabled) return
            animate = tones.motionEnabled && byPointer
            requested()
            animate = false
        }
        labelColor: selected ? tones.accent : tones.ink
        Accessible.checkable: true
        Accessible.checked: selected
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 3
            width: 4; height: width; radius: 2
            color: modeButton.tones.accent
            opacity: modeButton.selected ? 1 : 0
            scale: Style.reduced ? 1 : 0.9 + 0.1 * opacity
            Behavior on opacity {
                enabled: modeButton.animate
                NumberAnimation {
                    duration: 120
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Style.feedbackEase
                }
            }
        }
    }

    component ModeSlot: Loader {
        anchors.verticalCenter: parent.verticalCenter
        active: root.shuffle || root.loop
        visible: active
    }

    ModeSlot {
        sourceComponent: ModeButton {
            id: shuffleButton
            enabled: root.shuffle
            label: "Shuffle"
            selected: !!root.media.shuffleMode.value
            ModeIcon {
                tint: shuffleButton.labelColor
                weight: 2.6
                path: "M2 6h2.4c5.8 0 7 12 13 12H22m-3.5-3.5L22 18l-3.5 3.5"
                    + "M2 18h2.4c2.2 0 3.8-1.8 5.2-4.1m4.8-4C15.8 7.5 17 6 19 6h3m-3.5-3.5L22 6l-3.5 3.5"
            }
            onRequested: root.media.shuffleMode.request(selected ? 0 : 1)
        }
    }
    TrackButton { forward: false }
    GlyphButton {
        primary: true
        iconSize: root.compact ? 24 : 30
        label: root.media.activityShortcut.label
        symbol: root.media.activityShortcut.icon
        fallback: root.media.activityShortcut.fallback
        enabled: !!root.player?.canTogglePlaying
        onActivated: byPointer => root.media.togglePlayback(byPointer)
    }
    TrackButton { forward: true }
    ModeSlot {
        sourceComponent: ModeButton {
            id: repeatButton
            enabled: root.loop
            readonly property int mode: root.media.repeatMode.value
            selected: mode !== MprisLoopState.None
            label: mode === MprisLoopState.Track ? "Repeat one" : selected ? "Repeat all" : "Repeat off"
            ModeIcon {
                tint: repeatButton.labelColor
                weight: 2.3
                path: "M3 11V8a3 3 0 0 1 3-3h14m-3-3 3 3-3 3M21 13v3a3 3 0 0 1-3 3H4m3-3-3 3 3 3"
            }
            ModeIcon {
                tint: repeatButton.labelColor
                weight: 1.85
                path: "M10 10l2-1.4v6.8m-2 0h4"
                opacity: repeatButton.mode === MprisLoopState.Track ? 1 : 0
                HoverFade on opacity {
                    enabled: repeatButton.animate
                    duration: Style.feedbackMs
                }
            }
            onRequested: root.media.repeatMode.request(
                mode === MprisLoopState.None ? MprisLoopState.Playlist
                : mode === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None)
        }
    }
}

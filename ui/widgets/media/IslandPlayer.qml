pragma ComponentBehavior: Bound
import QtQuick
import "../.."
import Quickshell.Services.Mpris

Column {
    id: root
    required property var media
    property real foldInset: 0
    readonly property var tones: media.tones
    readonly property MprisPlayer player: media.player
    readonly property bool selectable: media.players.length > 1 || !!media.pinned
    property bool choosing: false
    onSelectableChanged: if (!selectable) choosing = false
    Keys.onEscapePressed: event => {
        if (!choosing) {
            event.accepted = false
            return
        }
        choosing = false
        selector.forceActiveFocus()
    }

    component Caption: Text {
        id: caption
        font.family: root.tones.family
        font.pixelSize: 13
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        HoverHandler { id: hover; enabled: caption.truncated }
        PanelHint {
            tones: root.tones
            label: caption.text
            requested: hover.hovered && caption.truncated
        }
        color: root.tones.muted
    }

    Item {
        width: parent.width; height: details.height + 4
        Item {
            id: details
            readonly property bool compact: width < 150
            readonly property bool albumLine: compact && !!root.media.data.artist && !!root.media.data.album
            readonly property int titleY: albumLine ? 0 : 7
            x: 72 + root.foldInset
            // Keep the final text layout throughout the fold.
            width: parent.width - 72
            height: compact ? 64 : 58
            Caption {
                width: parent.width
                y: details.titleY
                font.pixelSize: 15
                font.bold: true
                color: root.tones.ink
                text: root.media.track || "Untitled"
            }
            Caption {
                y: details.titleY + 25; width: parent.width
                text: (details.compact ? root.media.data.artist || root.media.data.album
                    : [root.media.data.artist, root.media.data.album].filter(Boolean).join(" · "))
                    || (root.media.active ? "Playing" : root.player?.playbackState === MprisPlaybackState.Paused
                        ? "Paused" : "Stopped")
            }
            Caption {
                visible: details.albumLine
                y: 43; width: parent.width
                text: root.media.data.album
            }
        }
    }

    // Quickshell extrapolates position locally. Only refresh while the panel is alive.
    Timer {
        interval: 500
        repeat: true
        running: root.visible && root.media.timed && root.media.active && !timeline.pressed
        onTriggered: root.player?.positionChanged()
    }
    SliderTrack {
        id: timeline
        x: root.foldInset
        width: Math.max(0, parent.width - 2 * x)
        visible: root.media.timed
        enabled: root.media.seekable
        label: "Playback position"
        tones: root.tones
        height: 28
        thumbSize: 12
        filled: true
        // A half-second playback tick often advances less than one pixel.
        minimumAnimationDistance: 1
        readonly property real elapsed: Math.max(0, Math.min(root.media.duration, root.player?.position ?? 0))
        property real preview: -1
        property MprisPlayer origin: null
        property int trackId: -1
        readonly property bool sameTrack: origin === root.player && trackId === root.player?.uniqueId
        fraction: preview >= 0 && sameTrack ? preview : root.media.duration ? elapsed / root.media.duration : 0
        onSeek: ratio => {
            if (preview < 0) {
                origin = root.player
                trackId = origin.uniqueId
            }
            preview = ratio
        }
        // Commit once, and never apply an old drag to a new track.
        onReleased: {
            if (sameTrack && preview >= 0) root.media.seek(preview * root.media.duration)
            preview = -1
        }
        onCanceled: preview = -1
        onNudge: steps => root.media.seek(elapsed + steps * 5)
        onScroll: delta => root.media.seek(elapsed + delta / 120 * 5)
    }

    function time(seconds) {
        const whole = Math.floor(seconds)
        const hours = Math.floor(whole / 3600)
        const minutes = Math.floor(whole / 60) % 60
        const prefix = hours ? hours + ":" + String(minutes).padStart(2, "0") : minutes
        return prefix + ":" + String(whole % 60).padStart(2, "0")
    }

    component Transport: PanelButton {
        id: button
        required property string symbol
        required property string description
        required property string fallback
        label: ""
        tones: root.tones
        Accessible.name: description
        width: primary ? 38 : 32; height: width; radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        SwapGlyph {
            buttonIcon: true
            alternate: button.primary && root.media.active
            animate: button.primary && root.media.animatePlayback
            anchors.centerIn: parent
            family: root.tones.family
            choices: [button.symbol]
            fallback: button.fallback
            tint: button.primary ? root.tones.paper : root.tones.ink
            size: button.primary ? 24 : 21
        }
    }

    Item {
        id: transport
        x: root.foldInset
        width: Math.max(0, parent.width - 2 * x)
        // Even hour-long timestamps must fit at the minimum popup width.
        readonly property bool stacked: parent.width < 258
        // A live stream replaces the track with a divider at the same height.
        height: controls.height + (stacked ? 18 : 0) + (root.media.timed ? 0 : timeline.height)
        Rectangle {
            visible: !timeline.visible
            y: (height + parent.height - controls.height) / 2; width: parent.width; height: 1
            color: root.tones.line
        }
        Caption {
            visible: timeline.visible
            y: transport.stacked ? 0 : (controls.height - height) / 2
            font.pixelSize: 12
            width: transport.stacked ? parent.width / 2 : controls.x - 2
            text: root.time(timeline.fraction * root.media.duration)
        }
        Row {
            id: controls
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            spacing: 10
            Transport {
                description: "Previous track"; symbol: "󰒮"; fallback: "|◀"
                enabled: !!root.player?.canGoPrevious
                onActivated: if (enabled) root.player.previous()
            }
            Transport {
                primary: true
                description: root.media.active ? "Pause" : "Play"
                symbol: root.media.active ? "󰏤" : "󰐊"
                fallback: root.media.active ? "Ⅱ" : "▶"
                enabled: !!root.player?.canTogglePlaying
                onActivated: root.media.togglePlayback(pointerActivation)
            }
            Transport {
                description: "Next track"; symbol: "󰒭"; fallback: "▶|"
                enabled: !!root.player?.canGoNext
                onActivated: if (enabled) root.player.next()
            }
        }
        Caption {
            visible: timeline.visible
            anchors.right: parent.right
            y: transport.stacked ? 0 : (controls.height - height) / 2
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 12
            width: transport.stacked ? parent.width / 2 : controls.x - 2
            text: root.time(root.media.duration)
        }
    }

    // Discovering another player must never displace the playback controls.
    MouseArea {
        id: selector
        visible: root.selectable
        width: parent.width; height: 36
        enabled: root.selectable
        hoverEnabled: true
        activeFocusOnTab: enabled
        cursorShape: Qt.PointingHandCursor
        Accessible.role: Accessible.Button
        Accessible.name: "Choose player, " + root.media.playerName
        Accessible.onPressAction: toggle()
        function toggle(pointer = false) {
            if (!enabled) return
            root.choosing = !root.choosing
            if (root.choosing && !pointer) choices.focusCurrent()
        }
        onClicked: toggle(true)
        Keys.onReturnPressed: toggle()
        Keys.onEnterPressed: toggle()
        Keys.onSpacePressed: toggle()
        FocusRing { tones: root.tones }
        Caption {
            id: prompt
            anchors.verticalCenter: parent.verticalCenter
            text: "Player"
        }
        Caption {
            id: sourceName
            anchors.right: parent.right
            anchors.rightMargin: 20
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - prompt.width - 28)
            font.pixelSize: 12
            color: selector.activeFocus || selector.containsMouse ? root.tones.ink : root.tones.accent
            HoverFade on color { enabled: root.tones.motionEnabled && !selector.activeFocus }
            text: root.media.playerName
        }
        Glyph {
            anchors.right: parent.right
            buttonIcon: true
            anchors.verticalCenter: parent.verticalCenter
            family: root.tones.family
            icon: "󰅀"; fallback: "v"; size: 15
            tint: sourceName.color
            rotation: root.choosing ? 180 : 0
        }
    }

    ChoiceList {
        id: choices
        width: parent.width
        visible: root.choosing
        topPadding: 14
        tones: root.tones
        current: root.media.pinned?.dbusName ?? ""
        // Read changing metadata in the row's binding so the model stays intact.
        options: !visible ? [] : [{value: ""}, ...root.media.players.map(p => ({value: p.dbusName, player: p}))]
        labelFor: option => option.player
            ? [root.media.nameOf(option.player), root.media.titleOf(option.player)].filter(Boolean).join(" · ")
            : "Automatic"
        onChosen: value => {
            root.media.pinned = root.media.players.find(p => p.dbusName === value) ?? null
            root.choosing = false
            selector.forceActiveFocus()
        }
    }
}

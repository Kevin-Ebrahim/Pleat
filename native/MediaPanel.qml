pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Mpris

Column {
    id: root
    required property var media
    property bool island: false
    readonly property var tones: media.tones
    readonly property MprisPlayer player: media.player
    readonly property bool selectable: media.players.length > 1 || !!media.pinned
    property bool choosing: false
    onSelectableChanged: if (!selectable) choosing = false

    component Caption: Text {
        font.family: root.tones.family
        font.pixelSize: 13
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        color: root.tones.muted
    }

    Item {
        width: parent.width; height: details.height + 4
        Rectangle {
            id: sleeve
            visible: !root.island
            y: (details.height - height) / 2
            width: 76; height: width; radius: 12
            color: Qt.alpha(root.tones.accent, 0.12)
            // Keep a record in the same space for streams without artwork.
            Rectangle {
                anchors.centerIn: parent
                visible: cover.status !== Image.Ready
                width: 58; height: width; radius: width / 2
                color: root.tones.paper
                Repeater {
                    model: 3
                    Rectangle {
                        required property int index
                        anchors.centerIn: parent
                        width: 48 - index * 8; height: width; radius: width / 2
                        color: "transparent"
                        border.color: Qt.alpha(root.tones.accent, 0.22)
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 21; height: width; radius: width / 2
                    color: root.tones.accent
                    Rectangle {
                        anchors.centerIn: parent
                        width: 5; height: 5; radius: 3
                        color: root.tones.paper
                    }
                }
            }
            Image {
                id: cover
                anchors.fill: parent
                source: root.island ? "" : root.media.artUrl
                asynchronous: true
                sourceSize: Qt.size(192, 192)
                fillMode: Image.PreserveAspectCrop
                clip: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { enabled: !Style.reduced; NumberAnimation { duration: 150 } }
            }
        }

        Item {
            id: details
            readonly property bool compact: width < 150
            readonly property bool simple: root.island && !root.selectable
            x: root.island ? 72 : sleeve.width + 15
            width: parent.width - x; height: simple ? (compact ? 64 : 58) : compact ? 94 : 76
            Caption {
                width: parent.width
                y: details.simple && !details.compact ? 7 : 0
                font.pixelSize: root.island ? 15 : 16
                font.bold: true
                color: root.tones.ink
                text: root.media.track || "Untitled"
            }
            Caption {
                y: details.simple && !details.compact ? 32 : 25; width: parent.width
                text: (details.compact ? root.media.data.artist || root.media.data.album
                    : [root.media.data.artist, root.media.data.album].filter(Boolean).join(" · "))
                    || (root.media.active ? "Playing" : root.player?.playbackState === MprisPlaybackState.Paused
                        ? "Paused" : "Stopped")
            }
            Caption {
                visible: details.compact && !!root.media.data.artist && !!text
                y: 43; width: parent.width
                text: root.media.data.album
            }
            MouseArea {
                id: selector
                visible: !details.simple
                anchors.bottom: parent.bottom
                width: parent.width; height: 30
                enabled: root.selectable
                hoverEnabled: true
                activeFocusOnTab: enabled
                cursorShape: Qt.PointingHandCursor
                Accessible.role: Accessible.Button
                Accessible.name: "Choose player, " + root.media.playerName
                Accessible.onPressAction: toggle()
                function toggle() { if (enabled) root.choosing = !root.choosing }
                onClicked: toggle()
                Keys.onReturnPressed: toggle()
                Keys.onEnterPressed: toggle()
                Keys.onSpacePressed: toggle()
                Caption {
                    id: sourceName
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - (root.selectable ? 20 : 0))
                    font.pixelSize: 12
                    color: selector.activeFocus || selector.containsMouse ? root.tones.ink : root.tones.accent
                    text: root.media.playerName
                }
                Glyph {
                    x: sourceName.width + 4
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.selectable
                    family: root.tones.family
                    icon: "󰅀"; fallback: "v"; size: 15
                    tint: sourceName.color
                    rotation: root.choosing ? 180 : 0
                }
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
        width: parent.width
        visible: root.media.timed
        enabled: root.media.seekable
        label: "Playback position"
        tones: root.tones
        height: root.island ? 28 : 36
        thumbSize: root.island ? 12 : 14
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
        width: root.island ? (primary ? 38 : 32) : (primary ? 46 : 38); height: width; radius: width / 2
        anchors.verticalCenter: parent.verticalCenter
        scale: primary && hovered ? 1.05 : 1
        Behavior on scale { enabled: !Style.reduced; NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
        Glyph {
            anchors.centerIn: parent
            family: root.tones.family
            icon: button.symbol
            fallback: button.fallback
            tint: button.primary ? root.tones.paper : root.tones.ink
            size: button.primary ? 24 : 21
        }
    }

    Item {
        id: transport
        width: parent.width
        // Even hour-long timestamps must fit at the minimum popup width.
        readonly property bool stacked: width < (root.island ? 258 : 276)
        // The fold temporarily hides the entire timeline, even on timed tracks.
        height: controls.height + (stacked ? 18 : 0) + (root.media.timed ? 0 : 36)
        Rectangle {
            visible: !timeline.visible
            y: 17; width: parent.width; height: 1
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
                onActivated: root.media.trigger()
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

    ChoiceList {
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

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var media
    property real frameWidth: width
    // Keep the artwork and title inside the narrowing island together.
    readonly property real foldInset: Math.max(0, (width - frameWidth) / 2 + 8)
    readonly property int artworkSize: 58
    readonly property int artworkGap: 14
    readonly property int artworkSlot: artworkSize + artworkGap
    readonly property var tones: media.tones
    readonly property bool selectable: media.players.length > 1 || !!media.pinned
    property bool choosing: false
    onSelectableChanged: if (!selectable) choosing = false
    function handleEscape() {
        if (!choosing) return false
        choosing = false
        selector.forceActiveFocus()
        return true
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
            x: root.artworkSlot + root.foldInset
            // Keep the final text layout throughout the fold.
            width: parent.width - root.artworkSlot
            height: compact ? 64 : root.artworkSize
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
                    || root.media.playbackLabel
            }
            Caption {
                visible: details.albumLine
                y: 43; width: parent.width
                text: root.media.data.album
            }
        }
    }

    MediaSeekBar {
        id: timeline
        media: root.media
        x: root.foldInset
        width: Math.max(0, parent.width - 2 * x)
        height: 28
        thumbSize: 12
        sampleInterval: 500
        // A half-second playback tick often advances less than one pixel.
        minimumAnimationDistance: 1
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
            text: root.media.formatTime(timeline.seconds)
        }
        MediaTransport {
            id: controls
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            media: root.media
            compact: true
        }
        Caption {
            visible: timeline.visible
            anchors.right: parent.right
            y: transport.stacked ? 0 : (controls.height - height) / 2
            horizontalAlignment: Text.AlignRight
            font.pixelSize: 12
            width: transport.stacked ? parent.width / 2 : controls.x - 2
            text: root.media.formatTime(root.media.duration)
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
            if (pointer) root.forceActiveFocus()
            else if (root.choosing) choices.focusCurrent()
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
            color: colorFade.value
            ColorFade {
                id: colorFade
                motionEnabled: root.tones.motionEnabled && !selector.activeFocus
                target: selector.activeFocus || selector.containsMouse ? root.tones.ink : root.tones.accent
            }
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
            if (byPointer) root.forceActiveFocus()
            else selector.forceActiveFocus()
        }
    }
}

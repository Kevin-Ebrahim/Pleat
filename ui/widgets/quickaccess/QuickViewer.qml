pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var access
    required property var entries
    required property bool wallpapers
    required property int position
    property real availableHeight: Infinity
    signal seek(int index)
    readonly property var tones: access.tones
    readonly property var entry: entries[position]
    readonly property bool current: wallpapers && position === access.catalog.wallpaper
    spacing: 9
    function select(index, pointer) {
        if (index === position) return
        scroll.stop()
        if (strip.flicking) strip.cancelFlick()
        preview.prepareChange(pointer)
        seek(index)
    }
    function stepBy(step, pointer = false) {
        if (entries.length) select((position + step + entries.length) % entries.length, pointer)
    }
    Keys.onLeftPressed: stepBy(-1)
    Keys.onRightPressed: stepBy(1)
    Item {
        id: heading
        width: parent.width; height: 36
        PanelIconButton {
            tones: root.tones
            label: "Previous"; icon: "󰅁"; fallback: "‹"
            enabled: root.entries.length > 1
            visible: enabled
            onActivated: byPointer => root.stepBy(-1, byPointer)
        }
        Column {
            anchors.centerIn: parent
            width: parent.width - (root.entries.length > 1 ? 74 : 0)
            Text {
                id: name
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
                text: root.entry?.label.replace(/\s+/g, " ").trim() || "Untitled"
                maximumLineCount: 1
                textFormat: Text.PlainText
                font.family: root.tones.family
                font.pixelSize: 13
                color: root.tones.ink
                HoverHandler { id: hover }
                PanelHint { tones: root.tones; label: name.text; requested: hover.hovered && name.truncated }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: (root.position + 1) + " / " + root.entries.length
                font.family: root.tones.family
                font.pixelSize: 11
                color: root.tones.muted
            }
        }
        PanelIconButton {
            anchors.right: parent.right
            tones: root.tones
            label: "Next"; icon: "󰅂"; fallback: "›"
            enabled: root.entries.length > 1
            visible: enabled
            onActivated: byPointer => root.stepBy(1, byPointer)
        }
    }
    QuickPreview {
        id: preview
        readonly property real controls: heading.height + actions.height + 2 * root.spacing
            + (playable ? playback.height + root.spacing : root.entries.length > 1 ? strip.height + root.spacing : 0)
        width: parent.width
        height: Math.min(width * 0.65, Math.max(72, root.availableHeight - controls))
        tones: root.tones
        entry: root.entry
        large: true
        thumbnailWhileLoading: !root.wallpapers && !root.entry?.video
        playable: !root.wallpapers && !!entry?.video
    }
    ListView {
        id: strip
        visible: !preview.playable && root.entries.length > 1
        readonly property int slots: Math.max(1, Math.min(count, root.access.stripSize))
        readonly property int stride: Math.floor((parent.width + spacing) / slots)
        width: stride * slots - spacing
        x: Math.round((parent.width - width) / 2)
        height: 38
        orientation: ListView.Horizontal
        clip: true
        spacing: 6
        boundsBehavior: Flickable.StopAtBounds
        keyNavigationEnabled: false
        highlightMoveDuration: 0
        cacheBuffer: 0
        model: visible ? root.entries : []
        currentIndex: root.position
        PanelScroll on contentX { id: scroll; widget: root.access }
        ListHover { id: stripHover; scrollBehavior: scroll }
        delegate: PanelButton {
            id: thumb
            required property int index
            required property var modelData
            width: strip.stride - strip.spacing
            height: strip.height
            hoverEnabled: stripHover.hoverEnabled
            tones: root.tones
            label: modelData.label
            labelOpacity: 0
            onActivated: byPointer => root.select(index, byPointer)
            QuickPreview {
                anchors.fill: parent
                anchors.margins: 2
                entry: thumb.modelData
                fullSize: root.wallpapers
                tones: root.tones
            }
            Rectangle {
                anchors.fill: parent
                radius: 8
                color: "transparent"
                border.width: root.tones.focusWidth
                border.color: thumb.index === root.position ? root.tones.accent : Qt.alpha(root.tones.ink, thumb.hoverProgress)
            }
        }
    }
    PanelButton {
        id: playback
        readonly property bool playing: !!preview.player?.playing
        readonly property int elapsed: preview.player?.position ?? 0
        readonly property int duration: preview.player?.duration ?? 0
        visible: preview.playable
        enabled: !preview.failed && !preview.starting
        width: parent.width
        tones: root.tones
        secondary: true
        label: preview.failed ? "Playback unavailable" : preview.starting ? "Starting…" : playing ? "Pause" : "Play"
        labelOpacity: preview.failed ? 1 : 0
        opacity: 1
        labelColor: preview.failed ? tones.muted : tones.ink
        onActivated: preview.toggle()
        Glyph {
            id: playIcon
            opacity: preview.failed ? 0 : 1 - starting.opacity
            x: Style.rowInset
            anchors.verticalCenter: parent.verticalCenter
            family: root.tones.family
            icon: playback.playing ? "󰏤" : "󰐊"
            fallback: playback.playing ? "Ⅱ" : "▷"
            size: 15
            buttonIcon: true
            tint: root.tones.ink
        }
        Spinner {
            id: starting
            anchors.centerIn: playIcon
            tones: root.tones
            active: preview.starting
        }
        Text {
            id: action
            visible: !preview.failed
            anchors { left: playIcon.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
            width: Math.ceil(Math.max(playLabel.advanceWidth, pauseLabel.advanceWidth))
            TextMetrics { id: playLabel; font: action.font; text: "Play" }
            TextMetrics { id: pauseLabel; font: action.font; text: "Pause" }
            font.family: root.tones.family
            font.pixelSize: playback.fontSize
            color: root.tones.ink
            text: playback.playing ? "Pause" : "Play"
        }
        ProgressTrack {
            visible: !preview.failed
            anchors { left: action.right; right: time.left; margins: 9; verticalCenter: parent.verticalCenter }
            height: 3
            color: root.tones.line
            fillColor: root.tones.accent
            value: playback.duration ? playback.elapsed / playback.duration : 0
        }
        Text {
            id: time
            visible: !preview.failed
            anchors { right: parent.right; rightMargin: Style.rowInset; verticalCenter: parent.verticalCenter }
            font.family: root.tones.family
            font.pixelSize: 11
            color: root.tones.ink
            horizontalAlignment: Text.AlignRight
            width: Math.ceil(clockSize.advanceWidth)
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 9
            TextMetrics { id: clockSize; font: time.font; text: "00:00 / 00:00" }
            readonly property string total: playback.duration ? preview.timestamp(playback.duration) : preview.poster?.duration ?? ""
            text: preview.timestamp(playback.elapsed) + (total ? " / " + total : "")
        }
    }
    Row {
        id: actions
        width: parent.width
        spacing: 8
        PanelButton {
            id: copy
            readonly property bool copied: root.access.copied === root.entry?.value
            visible: !root.wallpapers
            enabled: !!root.entry
            width: (parent.width - parent.spacing) / 2
            tones: root.tones
            secondary: true
            label: copied ? "Copied" : "Copy"
            labelOpacity: 0
            labelColor: copied ? tones.accent : tones.ink
            onActivated: byPointer => root.access.copy(root.entry, byPointer)
            Row {
                anchors.centerIn: parent
                spacing: 6
                Glyph {
                    anchors.verticalCenter: parent.verticalCenter
                    family: root.tones.family
                    icon: copy.copied ? "󰄬" : "󰆏"
                    fallback: copy.copied ? "✓" : "⧉"
                    size: 14
                    tint: copy.labelColor
                }
                Text {
                    id: copyLabel
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.ceil(copiedSize.advanceWidth)
                    horizontalAlignment: Text.AlignHCenter
                    TextMetrics { id: copiedSize; font: copyLabel.font; text: "Copied" }
                    font.family: root.tones.family
                    font.pixelSize: copy.fontSize
                    color: copy.labelColor
                    text: copy.label
                }
            }
        }
        PanelButton {
            readonly property bool applying: root.wallpapers && root.access.pending === root.entry?.value
            width: root.wallpapers ? parent.width : copy.width
            tones: root.tones
            enabled: !!root.entry && (!root.wallpapers || (!preview.loading && (!preview.failed || root.entry.video)
                && !root.access.pending && !root.access.loading && !root.current))
            primary: root.wallpapers && enabled
            secondary: !primary
            opacity: enabled || applying || root.current ? 1 : 0.45
            labelColor: primary ? tones.paper : root.current ? tones.muted : tones.ink
            label: !root.wallpapers ? "Open ↗" : applying ? "Applying…" : root.current ? "Current wallpaper" : "Set wallpaper"
            onActivated: {
                if (root.wallpapers) root.access.apply(false, root.entry.value)
                else if (!Qt.openUrlExternally(preview.file)) root.access.error = "Could not open capture"
            }
        }
    }
}

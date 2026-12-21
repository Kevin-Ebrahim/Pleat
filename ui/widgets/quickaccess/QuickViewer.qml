pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var access
    required property var entries
    required property bool wallpapers
    required property int position
    signal seek(int index)
    readonly property var tones: access.tones
    readonly property var entry: entries[position]
    readonly property bool current: wallpapers && position === access.catalog.wallpaper
    spacing: 9
    function select(index, pointer) {
        if (index === position) return
        preview.prepareChange(pointer)
        seek(index)
    }
    function stepBy(step, pointer = false) {
        if (entries.length) select((position + step + entries.length) % entries.length, pointer)
    }
    Keys.onLeftPressed: stepBy(-1)
    Keys.onRightPressed: stepBy(1)
    Item {
        width: parent.width; height: 36
        PanelIconButton {
            tones: root.tones
            label: "Previous"; icon: "󰅁"; fallback: "‹"
            enabled: root.entries.length > 1
            onActivated: root.stepBy(-1, pointerActivation)
        }
        Column {
            anchors.centerIn: parent
            width: parent.width - 74
            Text {
                id: name
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
                text: root.entry?.label ?? ""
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
            onActivated: root.stepBy(1, pointerActivation)
        }
    }
    QuickPreview {
        id: preview
        width: parent.width; height: width * 0.65
        tones: root.tones
        entry: root.entry
        large: true
        playable: !root.wallpapers && !!entry?.video
        visible: !playable || !failed
    }
    Row {
        id: strip
        visible: !preview.playable && root.entries.length > 1
        width: parent.width
        spacing: 6
        readonly property int count: Math.min(root.entries.length, 5)
        // Selecting a thumbnail never moves the other targets under the pointer.
        property int first: 0
        function reveal(index) {
            if (index < first || index >= first + count)
                first = Math.max(0, Math.min(index - Math.floor(count / 2), root.entries.length - count))
        }
        Component.onCompleted: reveal(root.position)
        Connections {
            target: root
            function onPositionChanged() { strip.reveal(root.position) }
        }
        Repeater {
            model: strip.visible ? strip.count : 0
            PanelButton {
                id: thumb
                required property int index
                readonly property int target: strip.first + index
                width: (strip.width + strip.spacing) / strip.count - strip.spacing; height: 38
                tones: root.tones
                label: root.entries[target]?.label ?? ""
                labelOpacity: 0
                onActivated: root.select(target, pointerActivation)
                QuickPreview {
                    anchors.fill: parent
                    anchors.margins: 2
                    entry: root.entries[thumb.target]
                    fullSize: true
                    tones: root.tones
                }
                Rectangle {
                    anchors.fill: parent
                    radius: 8
                    color: "transparent"
                    border.width: root.tones.focusWidth
                    border.color: thumb.target === root.position ? root.tones.accent : Qt.alpha(root.tones.ink, thumb.hoverProgress)
                }
            }
        }
    }
    Row {
        width: parent.width
        spacing: 8
        PanelButton {
            visible: preview.playable && !preview.failed
            enabled: !preview.starting
            width: parent.width / 2 - 4
            tones: root.tones
            secondary: true
            label: preview.starting ? "Starting…" : (preview.player?.playing ? "Pause " : "Play ") + preview.timestamp(preview.player?.position ?? 0)
            onActivated: preview.toggle()
        }
        PanelButton {
            width: preview.playable && !preview.failed ? parent.width / 2 - 4 : parent.width
            tones: root.tones
            enabled: !!root.entry && (!root.wallpapers || (!preview.loading && !root.access.pending && !root.access.loading && !root.current))
            primary: root.wallpapers && enabled
            secondary: !primary
            label: !root.wallpapers ? "Open ↗" : root.access.pending ? "Applying…" : root.current ? "Current wallpaper" : "Set wallpaper"
            onActivated: {
                if (root.wallpapers) root.access.apply(false, root.entry.value)
                else Qt.openUrlExternally(preview.file)
            }
        }
    }
}

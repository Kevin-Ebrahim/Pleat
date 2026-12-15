pragma ComponentBehavior: Bound
import QtQuick
import ".."

// Measure the reading independently of the animated island. Only the available
// space on this side decides whether to show the full reading or just its icon.
Item {
    id: end
    required property ActivitySlot slot
    required property var clock
    required property real room
    readonly property bool leading: slot.side === "left"
    readonly property StatusWidget current: slot.current
    property StatusWidget outgoing: null
    onCurrentChanged: if (current || !extent) outgoing = current
    readonly property StatusWidget target: current ?? outgoing
    readonly property WidgetState provider: target?.provider ?? null
    readonly property MediaState media: provider as MediaState
    readonly property bool playerOpen: !!media && clock.host.owner === target && clock.panelActive
    // A page exchange can reverse while the cover is between the two positions.
    readonly property real coverFold: media && clock.panelActive && clock.host.switchingPages && !Style.reduced
        ? clock.reveal * target.page.blend : playerOpen ? clock.reveal : 0
    readonly property bool animate: !Style.reduced && !!provider?.tones.motionEnabled
    // The clock normally has 20 px of space beside its digits. Share the
    // outermost 4 px with the activity, keeping at least 16 px by the time.
    readonly property real outer: Math.max(8, 14 - clock.padding)
    readonly property real overlap: Math.min(4, Math.floor((clock.restingWidth - (clock.label?.width ?? 0)) / 2) - 16)
    readonly property real contentX: leading ? outer : 0
    readonly property int iconSize: media ? 18 : 12
    readonly property int textGap: 6
    readonly property real minimum: outer + iconSize - overlap
    readonly property real full: minimum + (media ? 0 : textGap + Math.ceil(measure.advanceWidth))
    readonly property real compact: room >= full ? full : room >= minimum ? minimum : 0
    readonly property bool running: !!current && (current.provider?.activityActive || clock.host.opened)
    property real extent: running ? compact : 0
    onExtentChanged: if (!extent && !current) outgoing = null
    Behavior on extent {
        enabled: end.animate
        NumberAnimation {
            duration: end.running ? 250 : 200
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    readonly property real space: leading ? clock.leftExtension : clock.rightExtension
    // The hit area stays fixed while the edge reveals it.
    readonly property real size: compact === full && (!clock.panelActive || clock.openExtension >= full) ? full : minimum
    readonly property real fade: Math.max(0, Math.min(1, (space - size + 12) / 12, 1 - clock.feedback.progress * 2))
    x: leading ? clock.leftExtension - size : clock.leftExtension + clock.restingWidth - overlap
    width: size + overlap
    height: clock.height
    visible: !!provider && (fade > 0 || coverFold > 0)

    TextMetrics {
        id: measure
        font.family: end.provider?.spec.font ?? Style.family
        font.pixelSize: 13
        font.bold: true
        text: end.provider?.activityText.replace(/[0-9]/g, "8") ?? ""
    }

    MouseArea {
        id: hit
        anchors.fill: parent
        property StatusWidget pressedTarget: null
        readonly property bool canToggle: !!end.media?.player?.canTogglePlaying
        property real contentScale: pressed && containsMouse && end.animate ? 0.97 : 1
        Behavior on contentScale {
            enabled: end.animate
            NumberAnimation {
                duration: hit.pressed ? Style.pressMs : Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        enabled: !!end.current && end.fade > 0.9 && !end.coverFold
        acceptedButtons: canToggle ? Qt.LeftButton | Qt.MiddleButton : Qt.LeftButton
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: [end.provider?.title, end.provider?.activityText].filter(Boolean).join(" ")
        function activate(immediate) {
            if (enabled) end.clock.popupRequested(end.current, immediate)
        }
        onPressed: pressedTarget = end.current
        onClicked: mouse => {
            if (pressedTarget !== end.current) return
            if (mouse.button === Qt.MiddleButton) end.media?.toggleCompact()
            else activate(false)
        }
        Keys.onReturnPressed: activate(true)
        Keys.onEnterPressed: activate(true)
        Keys.onSpacePressed: canToggle ? end.media.toggleCompact() : activate(true)
        Accessible.onPressAction: activate(true)
        FocusRing { tones: end.provider?.tones ?? Style; radius: height / 2 }
    }

    Loader {
        active: !!end.media
        x: end.contentX
        anchors.verticalCenter: parent.verticalCenter
        width: end.iconSize; height: width
        scale: hit.contentScale
        opacity: end.fade * Math.max(0, 1 - end.coverFold * 3)
        visible: opacity > 0
        sourceComponent: Item {
            id: wave
            readonly property bool playing: !!end.media?.active
            readonly property bool moving: visible && playing && end.animate && !!end.current
            property real phase: 0
            NumberAnimation on phase {
                running: wave.moving
                from: 0; to: 2 * Math.PI
                duration: 800
                loops: Animation.Infinite
                easing.type: Easing.Linear
            }
            Repeater {
                model: wave.playing ? [6, 14, 10, 16, 8] : [12, 12]
                Rectangle {
                    id: stem
                    required property int index
                    required property int modelData
                    anchors.verticalCenter: parent.verticalCenter
                    x: wave.playing ? index * 4 : 3 + index * 8
                    width: wave.playing ? 2 : 4
                    height: modelData
                    radius: 1
                    color: hit.containsMouse ? Style.ink : end.provider?.tones.accent ?? Style.accent
                    transform: Scale {
                        origin.y: stem.height / 2
                        yScale: wave.moving ? 1 + 0.2 * Math.sin(wave.phase + stem.index * 4 * Math.PI / 5) : 1
                    }
                }
            }
        }
    }

    Loader {
        active: !!end.provider && !end.media
        anchors.verticalCenter: parent.verticalCenter
        x: end.contentX
        opacity: end.fade
        scale: hit.contentScale
        sourceComponent: Row {
            spacing: end.textGap
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                choices: end.provider?.iconChoices ?? []
                fallback: end.provider?.fallback ?? ""
                width: end.iconSize
                size: 16
                family: measure.font.family
                tint: hit.containsMouse ? Style.ink : end.provider?.tint ?? Style.accent
            }
            Text {
                visible: end.size === end.full
                anchors.verticalCenter: parent.verticalCenter
                text: end.provider?.activityText ?? ""
                font: measure.font
                width: Math.ceil(measure.advanceWidth)
                color: end.provider?.data.running ? Style.ink : Style.muted
            }
        }
    }

    // Reveal the artwork from the waveform only as the player unfolds.
    Loader {
        active: end.playerOpen || end.coverFold > 0
        x: end.contentX * (1 - end.coverFold) + (21 - end.x - end.clock.padding) * end.coverFold - 7
        y: end.height * end.coverFold
        width: 72; height: 72
        clip: end.coverFold > 0
        opacity: Math.min(1, end.coverFold * 3)
        sourceComponent: Item {
            MediaTile {
                media: end.media
                paper: end.clock.dynamic?.surface.style.background ?? Style.paper
                x: 7
                y: (end.height - end.iconSize) / 2 * (1 - end.coverFold)
                    + (8 - (end.target?.page.scrollOffset ?? 0)) * end.coverFold
                // Render the image and its rounded mask once at the open size.
                width: 58
                transformOrigin: Item.TopLeft
                scale: end.iconSize / width * (1 - end.coverFold) + end.coverFold
            }
        }
    }
}

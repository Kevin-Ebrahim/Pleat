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
    readonly property real full: media ? clock.artSize + 34 : 36 + Math.ceil(measure.advanceWidth)
    readonly property real minimum: media ? clock.artSize + 8 : 28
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
    // Reserve both hit areas from the start. The animated edge only reveals them.
    readonly property real size: compact === full && (!clock.panelActive || clock.openExtension >= full) ? full : minimum
    readonly property real fade: Math.max(0, Math.min(1, (space - size + 12) / 12, 1 - clock.feedback.progress * 2))
    x: leading ? clock.leftExtension - size : clock.leftExtension + clock.restingWidth
    width: size
    height: clock.height
    visible: !!provider && (fade > 0 || coverFold > 0)

    TextMetrics {
        id: measure
        font.family: end.provider?.spec.font ?? Style.family
        font.pixelSize: 13
        font.bold: true
        text: end.provider?.activityText.replace(/[0-9]/g, "8") ?? ""
    }

    component Hit: MouseArea {
        id: hit
        property StatusWidget pressedTarget: null
        property bool transport: false
        property real contentScale: pressed && containsMouse && end.animate ? 0.97 : 1
        Behavior on contentScale {
            enabled: end.animate
            NumberAnimation {
                duration: hit.pressed ? Style.pressMs : Style.feedbackMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        height: end.height
        enabled: !!end.current && end.fade > 0.9 && !end.coverFold && (!transport || !!end.media?.player?.canTogglePlaying)
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        activeFocusOnTab: enabled
        Accessible.role: Accessible.Button
        Accessible.name: transport ? (end.media?.active ? "Pause" : "Play")
            : [end.provider?.title, end.provider?.activityText].filter(Boolean).join(" ")
        function activate(immediate) {
            if (!enabled) return
            if (transport) end.media.toggleCompact()
            else end.clock.popupRequested(end.current, immediate)
        }
        onPressed: pressedTarget = end.current
        onClicked: if (pressedTarget === end.current) activate(false)
        Keys.onReturnPressed: activate(true)
        Keys.onEnterPressed: activate(true)
        Keys.onSpacePressed: activate(true)
        Accessible.onPressAction: activate(true)
        FocusRing { tones: end.provider?.tones ?? Style; radius: height / 2 }
    }

    Hit {
        id: open
        width: end.size - wave.width
        x: end.leading ? 0 : wave.width
    }
    Hit {
        id: wave
        transport: true
        visible: width > 0 && opacity > 0
        width: end.media && end.size === end.full ? 26 : 0
        x: end.leading ? end.width - width : 0
        opacity: end.fade * Math.max(0, 1 - end.coverFold * 3)
        Row {
            anchors.centerIn: parent
            spacing: 2
            height: 18
            scale: wave.contentScale
            Repeater {
                model: !end.media ? [] : end.media.active ? [6, 14, 10, 16, 7] : [12, 12]
                Rectangle {
                    required property int modelData
                    anchors.verticalCenter: parent.verticalCenter
                    width: end.media?.active ? 2 : 4
                    height: modelData
                    radius: 1
                    color: wave.containsMouse ? Style.ink : end.provider?.tones.accent ?? Style.accent
                }
            }
        }
    }

    Loader {
        active: !!end.provider && !end.media
        anchors.centerIn: parent
        opacity: end.fade
        scale: open.contentScale
        sourceComponent: Row {
            spacing: 7
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                choices: end.provider?.iconChoices ?? []
                fallback: end.provider?.fallback ?? ""
                size: 16
                family: measure.font.family
                tint: open.containsMouse ? Style.ink : end.provider?.tint ?? Style.accent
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

    // Keep one thumbnail through the fold and follow a scrolled player page.
    Loader {
        active: !!end.media
        readonly property real start: open.x + (open.width - end.clock.artSize) / 2
        x: start * (1 - end.coverFold) + (21 - end.x - end.clock.padding) * end.coverFold - 7
        y: end.height * end.coverFold
        width: 72; height: 72
        clip: end.coverFold > 0
        opacity: Math.max(end.fade, Math.min(1, end.coverFold * 2))
        sourceComponent: Item {
            MediaTile {
                media: end.media
                paper: end.clock.dynamic?.surface.style.background ?? Style.paper
                x: 7
                y: (end.height - end.clock.artSize) / 2 * (1 - end.coverFold)
                    + (8 - (end.target?.page.scrollOffset ?? 0)) * end.coverFold
                // Render the image and its rounded mask once at the open size.
                width: 58
                transformOrigin: Item.TopLeft
                scale: (end.clock.artSize * open.contentScale * (1 - end.coverFold) / width) + end.coverFold
            }
        }
    }
}

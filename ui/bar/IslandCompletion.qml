pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property BarClock clock
    readonly property int duration: clock.dynamic?.completion_ms ?? 3000
    property var queue: []
    readonly property var current: queue[0] ?? null
    property string message: ""
    property color accent: Style.accent
    property bool animate: true

    // A provider can have at most one pending completion. Starting it again
    // invalidates that message, including while it waits behind another one.
    function enqueue(slot, text) {
        if (!duration || !text || !clock.model.members.includes(slot) || slot.provider.activityActive) return
        queue = [...queue.filter(entry => entry.slot !== slot), {slot, text}]
    }
    function prune() {
        if (!queue.length) return
        const live = queue.filter(entry => entry.slot?.provider?.available
            && clock.model.members.includes(entry.slot) && !entry.slot.provider.activityActive)
        if (live.length !== queue.length) queue = live
    }
    Connections {
        target: root.clock.model
        function onActiveChanged() { root.prune() }
        function onMembersChanged() { root.prune() }
    }
    onDurationChanged: if (!duration) queue = []
    onCurrentChanged: {
        if (!current) {
            expiry.stop()
            return
        }
        message = current.text
        accent = current.slot.provider.tones.accent
        animate = current.slot.provider.tones.motionEnabled
        expiry.restart()
    }
    Timer {
        id: expiry
        interval: root.duration
        onTriggered: root.queue = root.queue.slice(1)
    }

    // Extend the surface below an open page without changing its viewport.
    readonly property real maximum: clock.restingWidth + 2 * (clock.padding + clock.room)
    readonly property bool showing: !!current && maximum >= 144
        && (!clock.host.visible || clock.host.joined)
    // Long labels must not push a stack button out of the way.
    readonly property real extension: {
        if (!showing) return 0
        const limit = clock.model.active.length > clock.model.selected.length ? 154 : 260
        const desired = Math.min(maximum, limit, caption.implicitWidth + mark.size + row.spacing + 28)
        return Math.max(0, Math.ceil((desired - clock.restingWidth) / 2 - clock.padding))
    }
    property real progress: showing ? 1 : 0
    Behavior on progress {
        enabled: root.animate && !Style.reduced
        NumberAnimation {
            duration: root.showing ? 220 : 180
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    height: 32 * progress
    visible: progress > 0
    opacity: Math.max(0, 2 * progress - 1)
    Row {
        id: row
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 7
        height: 24
        Glyph {
            id: mark
            anchors.verticalCenter: parent.verticalCenter
            icon: "󰗠"
            fallback: "✓"
            size: 16
            tint: root.accent
        }
        Text {
            id: caption
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.max(0, root.width - mark.size - row.spacing - 24))
            text: root.message
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            font.family: root.clock.label?.font.family ?? Style.family
            font.pixelSize: 12
            color: root.clock.label?.color ?? Style.ink
        }
    }
}

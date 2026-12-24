pragma ComponentBehavior: Bound
import QtQuick
import ".."

IslandReveal {
    id: root
    required property BarClock clock
    readonly property int duration: clock.dynamic?.completion_ms ?? 3000
    property var queue: []
    readonly property var current: queue[0] ?? null
    readonly property bool clickable: !!current?.alert && showing && progress >= 0.95
    signal activated(StatusWidget slot)
    property string message: ""
    property bool alertIcon: false
    property color accent: Style.accent

    // A provider can have at most one pending completion. Starting it again
    // invalidates that message, including while it waits behind another one.
    function enqueue(slot, text) {
        if (!duration || !text || !clock.model.members.includes(slot) || slot.provider.activityActive) return
        queue = [...queue.filter(entry => entry.slot !== slot), {slot, text}]
    }
    function alert(slot, text) {
        if (!duration || !clock.feedback.configured(slot.provider) || clock.activeHost.owner === slot) return
        queue = [...queue.filter(entry => entry.slot !== slot), {slot, text, alert: true}]
    }
    function prune() {
        if (!queue.length) return
        const live = queue.filter(entry => entry.slot?.provider?.available
            && (entry.alert ? entry.slot.provider.alertActive && clock.feedback.configured(entry.slot.provider)
                            : clock.model.members.includes(entry.slot) && !entry.slot.provider.activityActive))
        if (live.length !== queue.length) queue = live
    }
    Connections {
        target: root.clock.model
        function onActiveChanged() { root.prune() }
        function onMembersChanged() { root.prune() }
    }
    Connections {
        target: root.clock
        function onDynamicChanged() { root.prune() }
    }
    onDurationChanged: if (!duration) queue = []
    onCurrentChanged: {
        if (!current) {
            expiry.stop()
            return
        }
        message = current.text
        alertIcon = !!current.alert
        accent = current.slot.provider.completionColor
        animate = current.slot.provider.tones.motionEnabled
        expiry.restart()
    }
    Timer {
        id: expiry
        interval: root.current?.alert ? 6000 : root.duration
        onTriggered: {
            if (hit.containsMouse && root.clickable) restart()
            else root.queue = root.queue.slice(1)
        }
    }

    // Extend the surface below an open page without changing its viewport.
    readonly property real maximum: clock.restingWidth + 2 * (clock.padding + clock.room)
    showing: !!current && maximum >= 144
        && (!clock.activeHost.visible || clock.activeHost.joined)
    // Long labels must not push a stack button out of the way.
    readonly property real extension: {
        if (!expanded) return 0
        const limit = clock.model.active.length > clock.model.selected.length ? 154 : 260
        const desired = Math.min(maximum, limit, caption.implicitWidth + mark.size + row.spacing + 28)
        return Math.max(0, Math.ceil((desired - clock.restingWidth) / 2 - clock.padding))
    }
    height: 32 * progress
    visible: progress > 0
    opacity: fade
    MouseArea {
        id: hit
        anchors.fill: parent
        enabled: root.clickable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            const slot = root.current.slot
            root.queue = root.queue.slice(1)
            root.activated(slot)
        }
    }
    ColorFade {
        id: captionTint
        target: root.clickable && hit.containsMouse ? root.accent : root.clock.label?.color ?? Style.ink
        motionEnabled: root.animate && root.alertIcon
    }
    PressFace {
        anchors.horizontalCenter: parent.horizontalCenter
        width: row.implicitWidth; height: 24
        down: root.clickable && hit.pressed && hit.containsMouse
        motionEnabled: root.animate
        Row {
            id: row
            spacing: 7
            height: 24
            Glyph {
                id: mark
                anchors.verticalCenter: parent.verticalCenter
                icon: root.alertIcon ? "󰖗" : "󰗠"
                fallback: "✓"
                size: 16
                tint: root.accent
            }
            Text {
                id: caption
                anchors.verticalCenter: parent.verticalCenter
                Binding on width {
                    when: root.showing
                    value: Math.min(caption.implicitWidth, Math.max(0, root.width - mark.size - row.spacing - 24))
                    restoreMode: Binding.RestoreNone
                }
                text: root.message
                textFormat: Text.PlainText
                elide: Text.ElideMiddle
                font.family: root.clock.label?.font.family ?? Style.family
                font.pixelSize: 12
                color: captionTint.value
            }
        }
    }
}

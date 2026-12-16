pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import Quickshell.Io
import ".."
import "Workspace.js" as Workspace
import "../components/Scroll.js" as Scroll

Item {
    id: root
    required property var monitor
    readonly property var skin: Style.bar.workspaces ?? ({})
    readonly property string indicator: skin.indicator ?? "numbers"
    readonly property bool compact: ["dots", "bars", "pills", "aurora"].includes(indicator)
    readonly property bool filled: !compact && indicator !== "frame" && indicator !== "underline"
    readonly property color accent: skin.active_color ?? Style.accent
    readonly property color warm: skin.urgent_color ?? Style.config.theme.palette.orange
    readonly property real gap: skin.gap ?? 3
    readonly property int current: monitor?.activeWorkspace?.id ?? 0
    readonly property var workspaces: Hyprland.workspaces.values
    readonly property var local: {
        const result = {}
        for (const ws of workspaces) {
            if (ws.id > 0 && ws.monitor === monitor) result[ws.id] = ws
        }
        return result
    }
    readonly property var ids: Workspace.visibleIds(skin, current, local, workspaces)
    readonly property real trackpadSpeed: skin.trackpad_speed ?? Style.config.trackpad_speed ?? 2
    property WorkspaceChip hoveredChip: null
    property int requested: 0
    signal switching()
    width: Math.max(0, row.width - gap) + 2 * (skin.padding ?? 5)
    height: Style.diameter

    function labelFont(weight) {
        return Qt.font({
            family: skin.font ?? Style.family,
            pixelSize: skin.font_size ?? 14,
            weight: skin.font_weight ?? weight,
            letterSpacing: skin.letter_spacing ?? 0
        })
    }

    // Keep a burst of wheel events relative to its last destination until
    // the compositor catches up. External changes take effect immediately.
    function activate(id) {
        switching()
        if (id === (requested || current)) return
        requested = id
        pending.restart()
        dispatch.send("workspace", String(id))
    }
    Timer {
        id: pending
        interval: 600
        property var sent: []
        function clear() {
            stop()
            sent = []
            root.requested = 0
        }
        onTriggered: {
            // Expire the wheel destination, but a slow dispatch can still need fallback.
            root.requested = 0
            if (!dispatch.running) sent = []
        }
    }
    onCurrentChanged: {
        switching()
        if (!requested && !pending.sent.length) return
        // Only actual dispatches can produce intermediate acknowledgements.
        const index = pending.sent.indexOf(current)
        if (index >= 0) pending.sent.splice(0, index + 1)
        if (current === requested) Qt.callLater(acknowledge)
        else if (index < 0) {
            pending.clear()
            wheel.remainder = 0
            if (dispatch.queued?.[0] === "workspace") dispatch.queued = null
        }
    }
    function acknowledge() {
        if (current === requested) pending.clear()
    }
    function focusWindow(window) {
        if (window.wayland) window.wayland.activate()
        else if (/^(0x)?[0-9a-f]+$/i.test(window.address))
            dispatch.send("window", "address:0x" + window.address.replace(/^0x/i, ""))
    }

    // Hyprland 0.54 prints "Invalid dispatcher" for Lua expressions but exits zero.
    Process {
        id: dispatch
        property string kind
        property string target
        property var queued: null
        function send(action, value) {
            if (running) {
                queued = [action, value]
                return
            }
            kind = action
            target = value
            if (action === "workspace") pending.sent.push(Number(value))
            exec(["hyprctl", "dispatch", 'hl.dsp.focus({ ' + kind + ' = "' + target + '" })'])
        }
        stdout: StdioCollector { id: reply }
        onExited: code => {
            if ((kind !== "workspace" || pending.sent.includes(Number(target)))
                    && (code !== 0 || reply.text.trim() === "Invalid dispatcher"))
                Hyprland.dispatch((kind === "window" ? "focuswindow " : "workspace ") + target)
            if (queued) {
                const next = queued
                queued = null
                send(next[0], next[1])
            } else if (!root.requested) pending.sent = []
        }
    }

    function scroll(angle, pixels, phase) {
        if (phase === Qt.ScrollBegin) wheel.remainder = 0
        if (phase === Qt.ScrollMomentum) return
        const delta = Scroll.distance(angle, pixels, phase, trackpadSpeed) / 60
        if (!delta) return
        wheel.remainder = wheel.remainder * delta < 0 ? delta : wheel.remainder + delta
        const steps = Math.trunc(wheel.remainder)
        if (!steps) return
        wheel.remainder -= steps
        const index = ids.indexOf(requested || current)
        if (index >= 0) activate(ids[Math.max(0, Math.min(ids.length - 1, index + steps))])
    }
    WheelHandler {
        id: wheel
        property real remainder: 0
        enabled: root.skin.scroll ?? true
        target: null
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => root.scroll(event.angleDelta.y, event.pixelDelta.y, event.phase)
    }

    // Keep existing delegates alive when a window opens or moves. An ID can
    // return before its exit finishes, in which case its width reverses.
    ListModel {
        id: markers
        property bool ready: false
        function sync(ids, animate) {
            for (let i = count - 1; i >= 0; --i) {
                const removed = !ids.includes(get(i).number)
                if (removed && !animate) remove(i)
                else if (removed !== get(i).leaving) setProperty(i, "leaving", removed)
            }
            let index = 0
            for (const id of ids) {
                while (index < count && get(index).number < id) ++index
                if (index === count || get(index).number !== id) {
                    insert(index, {number: id, leaving: animate})
                    if (animate) setProperty(index, "leaving", false)
                }
                ++index
            }
        }
        function prune() {
            for (let i = count - 1; i >= 0; --i) {
                if (get(i).leaving && chips.itemAt(i)?.width === 0) remove(i)
            }
        }
    }
    Component.onCompleted: {
        markers.sync(ids, false)
        markers.ready = true
    }
    onIdsChanged: if (markers.ready) markers.sync(ids, !Style.reduced)

    Row {
        id: row
        x: root.skin.padding ?? 5
        anchors.verticalCenter: parent.verticalCenter
        Repeater {
            id: chips
            model: markers
            delegate: WorkspaceChip {
                strip: root
                onCollapsed: Qt.callLater(markers.prune)
            }
        }
    }
    readonly property WorkspaceChip selected: row.children.find(child => child.modelData === current) ?? null
    readonly property real selectionCenter: selection.center
    Rectangle {
        id: selection
        z: -1
        visible: !!root.selected
        opacity: root.selected?.presence ?? 0
        scale: root.selected?.pressScale ?? 1
        readonly property bool pill: root.indicator === "aurora" || root.indicator === "pills"
        property real center: root.selected?.center ?? 0
        x: center - width / 2
        y: (root.height - height) / 2 + (root.indicator === "underline" ? 11 : 0)
        width: root.compact ? (pill ? 20 : 16) : root.selected?.extent ?? 0
        height: root.compact ? (root.indicator === "bars" ? 4 : root.indicator === "pills" ? 8 : 6)
            : root.indicator === "underline" ? 2 : root.selected?.height ?? 0
        radius: root.compact ? height / 2 : root.selected?.corner ?? 0
        color: root.indicator === "frame" ? "transparent" : root.accent
        border.color: root.accent
        border.width: root.indicator === "frame" ? Style.focusWidth : 0
        Behavior on center {
            enabled: root.current > 0 && root.current === root.requested && !Style.reduced
            NumberAnimation {
                id: travel
                duration: 180
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        transform: Scale {
            origin.x: selection.width / 2
            xScale: selection.pill && travel.running ? 1.45 : 1
            Behavior on xScale {
                enabled: !Style.reduced
                NumberAnimation { duration: 95; easing.type: Easing.OutCubic }
            }
        }
        Repeater {
            model: root.indicator === "aurora" ? 3 : 0
            delegate: Rectangle {
                required property int index
                anchors.fill: parent
                anchors.margins: -2 * (index + 1)
                radius: height / 2
                color: Qt.alpha(root.accent, 0.13 - index * 0.04)
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."
import "Layout.js" as Layout

Item {
    id: root
    required property PopupHost host
    property PopupHost sideHost: host
    property PopupHost islandHost: host
    required property var monitor
    readonly property alias workspace: workspaces.current
    readonly property real clockWidth: clock.width + 2 * clock.padding
    readonly property var clockFill: plan.dynamic?.surface.style.background ?? Style.paper
    readonly property color clockColor: Array.isArray(clockFill) ? clockFill[0] : clockFill
    readonly property real clockSpace: plan.dynamic && scale === 1 && clockColor.a
        ? plan.dynamic.surface.width + 2 * clock.panelRoom : 0
    readonly property real clockMinimum: Math.max(clock.header.minimumWidth,
        (plan.dynamic?.surface.width ?? 0) + 2 * clock.needed)
    readonly property Region input: Region {
        x: preview.visible ? root.x + preview.x * root.scale : root.host.x
        y: preview.visible ? preview.y * root.scale : root.host.y
        width: preview.visible ? preview.width * root.scale
            : root.host.visible && (!root.host.joined || root.host.moving) && root.host.opacity > 0 ? root.host.width : 0
        height: preview.visible ? preview.height * root.scale : root.host.height
        radius: preview.visible ? 0 : root.host.radius
    }
    readonly property alias islandFeedback: clock.feedback
    Connections {
        target: root.islandFeedback.completion
        function onActivated(slot: StatusWidget) {
            if (slot.page.host.open(slot, {native: true}) !== null) slot.provider.alertActivated()
        }
    }
    property var buttons: []
    property var providers: []
    // Keep room for the minimum panel width even with large edge margins.
    x: Math.min(Style.edge, Math.max(0, (parent.width - Style.popupMinWidth) / 2))
    width: Math.max(1, parent.width - 2 * x)
    height: Style.top + Style.diameter
    transformOrigin: Item.TopLeft
    scale: plan.scale

    readonly property var plan: {
        const widths = Object.create(null)
        widths["bar.workspaces"] = workspaces.width
        for (const button of providers) {
            if (button?.visible) widths[button.spec.id] = button.width
        }
        const minimum = (clock.label?.width ?? 0) + 2 * Style.clockBadgeMargin
        return Layout.arrange(Style.config.islands ?? [], widths, width, Style.bar.gap ?? 8, minimum)
    }

    // Surfaces and hit regions follow the same visible edge.
    function position(entry) {
        if (!entry?.side) return entry?.x ?? 0
        return entry.x + (entry.side < 0 ? -clock.extension : clock.rightExtension)
    }

    function popupOrigin(anchor, moving) {
        // A pushed neighbor returns home as the clock folds. Aim there from
        // the first frame so the popup never has to double back.
        const left = moving ? plan.items[anchor.spec.id]?.x ?? anchor.x : anchor.x
        return x + (left + anchor.popupCenter) * scale
    }

    function describe() {
        return {
            scale,
            islands: plan.surfaces.map((group, index) => {
                const surface = islands.itemAt(index)
                return {id: group.id, x: x + surface.x * scale, width: surface.width * scale, widgets: group.members}
            })
        }
    }

    property bool navigating: false
    onNavigatingChanged: if (!navigating) clock.clearActivityFocus()
    function focusIsland() {
        if (!clock.visible || !clock.keyboardTarget || host.opened) return
        FocusMode.keyboard = true
        navigating = true
        clock.keyboardTarget.forceActiveFocus()
    }
    Keys.onEscapePressed: navigating = false
    function describeActivities() {
        if (!plan.dynamic) return undefined
        return activities.describe()
    }

    function findWidget(id) {
        return providers.find(button => button?.spec.id === id) ?? null
    }

    function adjustmentTarget(source) {
        const feedback = plan.dynamic?.feedback ?? []
        const matches = buttons.filter(button => button?.spec.source === source)
        return (matches.find(button => feedback.includes(button.spec.id)) ?? matches[0])?.provider
    }

    ActivityModel {
        id: activities
        usingShortcut: clock.usingShortcut
        owner: root.host.pinned ? root.host.owner as StatusWidget : null
    }

    // Region.item does not account for the bar's scale. Use the same
    // window coordinates as the islands, including the inset of each pill.
    component MemberRegion: Region {
        required property Item member
        property real inset: 0
        x: root.x + (member.x + inset) * root.scale
        y: (member.y + inset) * root.scale
        width: (member.width - 2 * inset) * root.scale
        height: (member.height - 2 * inset) * root.scale
    }

    function memberRegion(id) {
        if (id === "bar.workspaces") return workspaces.hitRegion
        if (id === "bar.clock" && plan.dynamic) return clock.hitRegion
        return findWidget(id)?.hitRegion
    }

    // A single model owns every provider, even when an entire island moves.
    function syncWidgets() {
        const config = LiveConfig.config
        // A shell reload can begin with a snapshot from before clock providers.
        const extra = config.auxiliary ?? (config.bar.clock.visible === false ? [] : [
            Object.assign({}, config.bar.clock, {id: "bar.clock", source: "clock", interactions: {left: "popup", right: "action"}, popup: {}})
        ])
        widgetModel.sync([...config.widgets, ...extra])
        const delegates = []
        for (let i = 0; i < repeater.count; ++i) delegates.push(repeater.itemAt(i))
        providers = delegates
        buttons = delegates.slice(0, config.widgets.length)
        const sources = config.islands.find(island => island.dynamic)?.dynamic.activities
        activities.configure(sources, findWidget)
        if (host.owner && ((host.owner instanceof StatusWidget && !providers.includes(host.owner)) || !host.owner.spec.popup
                           || !providers.includes(host.anchor) || !host.anchor.visible
                           || (host.trigger === clock && !sources)
                           || (host.pinned && !activities.members.includes(host.owner))))
            host.dismiss()
    }

    WidgetModel { id: widgetModel }
    Component.onCompleted: syncWidgets()
    Connections {
        target: LiveConfig
        function onConfigChanged() { root.syncWidgets() }
    }

    // Leave the resting clock in place as the expanded surface fades away.
    Island {
        bar: root
        group: root.plan.dynamic?.surface ?? {}
        visible: !!root.plan.dynamic && root.islandHost.joined && root.islandHost.opacity < 1
        extension: Math.min(clock.room, clock.closedExtension)
        rightExtension: Math.min(clock.room, clock.closedRightExtension)
        shoulder: root.shoulder
    }
    readonly property real shoulder: plan.surfaces.length === 1 ? 14 : Math.min(14, plan.gap / 2)
    Repeater {
        id: islands
        model: root.plan.surfaces.length
        onItemAdded: (index, item) => root.input.regions.push((item as Island).region)
        onItemRemoved: (index, item) => root.input.regions.splice(index, 1)
        delegate: Island {
            bar: root
            required property int index
            group: root.plan.surfaces[index] ?? {}
            origin: root.position(group)
            readonly property bool dynamic: group.id === root.plan.dynamic?.surface.id
            extension: dynamic ? clock.extension : 0
            rightExtension: dynamic ? clock.rightExtension : 0
            readonly property real notice: dynamic ? clock.feedback.completion.height : 0
            drop: (dynamic && root.islandHost.joined && !root.islandHost.moving ? root.islandHost.height : 0)
                + (clock.feedback.completion.clickable ? notice : 0)
            passiveDrop: clock.feedback.completion.clickable ? 0 : notice
            region.regions: {
                const regions = transparent && group.members ? group.members.map(root.memberRegion).filter(Boolean) : []
                if (dynamic) regions.push(leftStack.region, rightStack.region)
                return regions
            }
            shoulder: root.shoulder
            opacity: dynamic && root.islandHost.joined ? root.islandHost.opacity : 1
        }
    }

    Workspaces {
        id: workspaces
        readonly property Region hitRegion: MemberRegion { member: workspaces }
        monitor: root.monitor
        visible: root.plan.items["bar.workspaces"] !== undefined
        x: root.position(root.plan.items["bar.workspaces"])
        y: Style.top
    }

    // Badges are clock children and can extend outside its input region.
    component BadgeRegion: MemberRegion {
        x: root.x + (clock.x + member.x) * root.scale
        y: (clock.y + member.y) * root.scale
        width: member.visible ? member.width * root.scale : 0
    }

    BarClock {
        id: clock
        z: 1
        readonly property Region hitRegion: MemberRegion {
            member: clock
            x: root.x + (clock.x - clock.triggerPadding) * root.scale
            width: (clock.width + 2 * clock.triggerPadding) * root.scale
            regions: [
                BadgeRegion { member: clock.leadingBadge },
                BadgeRegion { member: clock.splitBadge },
                BadgeRegion { member: clock.trailingBadge }
            ]
        }
        onKeyboardTargetChanged: if (!keyboardTarget) root.navigating = false
        onVisibleChanged: if (!visible) root.navigating = false
        timeWidget: root.findWidget("bar.clock")
        // The compact clock owns the space reserved for badges up to the island edge.
        readonly property real triggerPadding: target || feedback.showing ? 0 : padding
        model: activities
        host: root.islandHost
        activeHost: root.host
        dynamic: root.plan.dynamic
        onPopupRequested: (target, immediate) => root.islandHost.toggle(target, timeWidget, clock, true, immediate)
        onOverflowRequested: immediate => overflowStack.toggle(immediate)
        onStackRequested: (leading, immediate) => (leading ? leftStack : rightStack).toggle(immediate)
        visible: !!dynamic && !!timeWidget
        x: root.position(root.plan.items["bar.clock"]) - extension
        y: Style.top
    }

    component BarPage: PopupPage {
        required property PopupTarget target
        parent: host.viewport
        widget: target.provider
        selected: host.owner === target
    }

    component Stack: ActivityStack {
        id: stack
        z: 2
        clock: clock
        page: BarPage { target: stack; host: root.islandHost }
        readonly property Region region: MemberRegion {
            member: stack
            width: stack.enabled ? stack.width * root.scale : 0
            radius: width / 2
        }
    }
    Stack { id: leftStack; leading: true }
    Stack { id: rightStack; leading: false }
    Stack { id: overflowStack; leading: false; overflow: true }

    WorkspacePreview {
        id: preview
        strip: workspaces
        available: !root.host.visible
    }

    Repeater {
        id: repeater
        model: widgetModel
        delegate: StatusWidget {
            id: slot
            required property string definition
            spec: JSON.parse(definition)
            dynamicClock: spec.id === "bar.clock" && !!root.plan.dynamic
            clockOffset: dynamicClock ? clock.readingOffset : 0
            clockPadding: dynamicClock ? clock.triggerPadding : 0
            twelveHour: spec.source === "world-clock"
                && ((root.providers.find(button => button?.spec.source === "clock")?.provider as ClockState)?.twelveHour ?? false)
            visible: !!provider?.available && (spec.id === "bar.clock" || root.buttons.includes(slot))
            readonly property Region hitRegion: MemberRegion {
                member: slot
                inset: slot.pillInset
                radius: slot.hitRadius * root.scale
            }
            x: root.position(root.plan.items[spec.id])
            y: Style.top
            popupOpen: root.host.opened && root.host.anchor === slot && (!dynamicClock || root.host.owner === slot)
            page: BarPage { target: slot; host: root.sideHost }
            islandPage: BarPage { target: slot; host: root.islandHost }
            onPopupRequested: (id, immediate) => {
                const target = root.findWidget(id)
                const player = target?.provider instanceof MediaState
                const member = activities.members.includes(target)
                const island = dynamicClock && root.host.canJoin(target) && (!player || member)
                const destination = island ? root.islandHost : root.sideHost
                destination.toggle(target, slot, island ? clock : null, island && player, immediate)
            }
            onVisibleChanged: if (!visible && root.host.anchor === slot) root.host.dismiss()
            Connections {
                target: slot.provider
                function onAlertActiveChanged() { if (!target?.alertActive) root.islandFeedback.completion.prune() }
                function onAlertRequested(message) { root.islandFeedback.completion.alert(slot, message) }
                function onFeedback(level, muted) { root.islandFeedback.show(slot.provider, level, muted) }
                function onStatusFeedback(label, value) {
                    if (root.islandFeedback.configured(slot.provider))
                        root.islandFeedback.showStatus(slot.provider, label, value)
                }
                function onActivityCompleted(message) { root.islandFeedback.completion.enqueue(slot, message) }
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "Layout.js" as Layout

Item {
    id: root
    required property PopupHost host
    required property var monitor
    readonly property alias workspace: workspaces.current
    readonly property real clockWidth: clock.width + 2 * clock.padding
    readonly property var clockFill: plan.dynamic?.surface.style.background ?? Style.paper
    readonly property color clockColor: Array.isArray(clockFill) ? clockFill[0] : clockFill
    readonly property real clockSpace: {
        if (!plan.dynamic || scale !== 1 || !clockColor.a) return 0
        const surface = plan.dynamic.surface
        const width = Math.min(host.options.width ?? 322, surface.width + 2 * plan.dynamic.room)
        return width >= surface.width + 2 * clock.needed ? width : 0
    }
    readonly property Region input: Region {
        x: root.host.x
        y: root.host.y
        width: root.host.visible && !root.host.joined && root.host.opacity > 0 ? root.host.width : 0
        height: root.host.height
        radius: root.host.radius
    }
    property var buttons: []
    // Keep room for the minimum panel width even with large edge margins.
    x: Math.min(Style.edge, Math.max(0, (parent.width - 240) / 2))
    width: Math.max(1, parent.width - 2 * x)
    height: Style.top + Style.diameter
    transformOrigin: Item.TopLeft
    scale: plan.scale

    readonly property var plan: {
        const widths = Object.create(null)
        widths["bar.clock"] = clock.restingWidth
        widths["bar.workspaces"] = workspaces.width
        for (const button of buttons) {
            if (button?.visible) widths[button.spec.id] = button.width
        }
        return Layout.arrange(Style.config.islands ?? [], widths, width, Style.bar.gap ?? 8)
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

    function findWidget(id) {
        return buttons.find(button => button?.spec.id === id) ?? null
    }

    // Keep the chosen player reachable after pausing, including from the
    // resting clock. An open centre panel keeps its owner until it folds.
    readonly property StatusWidget activity: {
        const ids = plan.dynamic?.activities ?? []
        if (host.trigger === clock && host.owner && ids.includes(host.owner.spec.id)) return host.owner
        const candidates = ids.map(id => findWidget(id)).filter(button => button?.visible)
        return candidates.find(button => button.active) ?? candidates[0] ?? null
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
        if (id === "bar.clock") return clock.hitRegion
        return findWidget(id)?.hitRegion
    }

    // A single model owns every provider, even when an entire island moves.
    function syncWidgets() {
        widgetModel.sync(LiveConfig.config.widgets)
        const delegates = []
        for (let i = 0; i < repeater.count; ++i) delegates.push(repeater.itemAt(i))
        buttons = delegates
        if (host.owner && (!buttons.includes(host.owner) || !host.owner.spec.popup
                           || (host.trigger === clock && host.owner !== activity)))
            host.dismiss()
    }

    WidgetModel { id: widgetModel }
    Component.onCompleted: syncWidgets()
    Connections {
        target: LiveConfig
        function onConfigChanged() { root.syncWidgets() }
    }

    Repeater {
        id: islands
        model: root.plan.surfaces.length
        onItemAdded: (index, item) => root.input.regions.push((item as Island).region)
        onItemRemoved: (index, item) => root.input.regions.splice(index, 1)
        delegate: Island {
            bar: root
            required property int index
            group: root.plan.surfaces[index] ?? {}
            readonly property bool dynamic: group.id === root.plan.dynamic?.surface.id
            extension: dynamic ? clock.extension : 0
            drop: dynamic && root.host.joined ? root.host.height : 0
            region.regions: transparent && group.members ? group.members.map(root.memberRegion).filter(Boolean) : []
            shoulder: root.plan.surfaces.length === 1 ? 14 : Math.min(14, root.plan.gap / 2)
        }
    }

    Workspaces {
        id: workspaces
        readonly property Region hitRegion: MemberRegion { member: workspaces }
        monitor: root.monitor
        visible: root.plan.items["bar.workspaces"] !== undefined
        x: root.plan.items["bar.workspaces"] ?? 0
        y: Style.top
    }

    BarClock {
        id: clock
        readonly property Region hitRegion: MemberRegion { member: clock }
        activity: root.activity
        host: root.host
        dynamic: root.plan.dynamic
        panelActive: root.host.trigger === clock && root.host.owner === activity
        onPopupRequested: root.host.toggle(activity, clock)
        visible: root.plan.items["bar.clock"] !== undefined
        x: (root.plan.items["bar.clock"] ?? 0) - extension
        y: Style.top
    }

    Repeater {
        id: repeater
        model: widgetModel
        delegate: StatusWidget {
            id: slot
            required property string definition
            spec: JSON.parse(definition)
            readonly property Region hitRegion: MemberRegion {
                member: slot
                inset: slot.pillInset
                radius: slot.hitRadius * root.scale
            }
            x: root.plan.items[spec.id] ?? 0
            y: Style.top
            popupOpen: root.host.opened && !root.host.trigger && root.host.owner === slot
            page: PopupPage {
                parent: root.host.viewport
                widget: slot.provider
                selected: root.host.owner === slot
                host: root.host
                width: (joined ? root.clockSpace : Math.min(options.width ?? 322, root.host.maxWidth)) - 42
                height: Math.min(options.height ?? implicitHeight, root.host.maxHeight)
            }
            onPopupRequested: root.host.toggle(slot)
            onVisibleChanged: if (!visible && root.host.owner === slot) root.host.dismiss()
            Connections {
                target: root.plan.dynamic?.feedback?.includes(slot.spec.id) ? slot.provider : null
                function onFeedback(level, muted) { clock.feedback.show(slot.provider, level, muted) }
            }
        }
    }
}

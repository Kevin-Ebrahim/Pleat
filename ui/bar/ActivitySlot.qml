import QtQuick
import ".."

QtObject {
    id: root
    required property string side
    required property StatusWidget owner
    property var members: []
    readonly property var active: members.filter(item => item?.provider?.available
        && item.provider.activityActive && !item.failed)
    property StatusWidget foreground: null
    readonly property StatusWidget current: owner && members.includes(owner) ? owner : foreground

    // A new arrival or a configuration reorder must not displace a live activity.
    onActiveChanged: {
        if (!active.includes(foreground)) foreground = active[0] ?? null
    }

    function configure(activities, findWidget) {
        const automatic = Array.isArray(activities)
        const ids = automatic ? activities : activities?.[side] ?? []
        members = ids.map(findWidget).filter(item => item && (!automatic || item.provider?.activitySide === side))
    }

    function describe() {
        return {current: current?.spec.id ?? null, active: active.map(item => item.spec.id)}
    }
}

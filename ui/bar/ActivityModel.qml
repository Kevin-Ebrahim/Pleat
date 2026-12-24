import QtQuick
import ".."

QtObject {
    id: root
    required property StatusWidget owner
    required property bool usingShortcut
    property var groups: [[]]
    readonly property var members: groups[0].concat(groups[1] ?? [])
    readonly property bool canPair: groups.length === 1 ? members.length > 1 : groups.every(group => group.length > 0)
    readonly property var active: members.filter(item => item?.provider?.available
        && item.provider.activityActive && !item.failed)
        .sort((a, b) => b.provider.activityPriority - a.provider.activityPriority)
    property var selected: []
    readonly property StatusWidget primary: selected[0] ?? null
    readonly property StatusWidget secondary: selected[1] ?? null
    readonly property ActivityShortcut shortcut: !secondary ? primary?.provider?.activityShortcut ?? null : null
    readonly property StatusWidget pinned: owner && members.includes(owner) ? owner : null

    // A flat list can swap either reading. A split list can only swap
    // readings from the same group, even when that group is alone on the left.
    function choices(current) {
        if (!current || !active.includes(current) || (!secondary && groups.length === 1)) return []
        const group = groups.find(list => list.includes(current))
        return active.filter(item => group?.includes(item) && (item === current || !selected.includes(item)))
    }

    function replace(current, next) {
        if (!selected.includes(current) || !choices(current).includes(next)) return
        selected = selected.map(item => item === current ? next : item)
    }

    function configure(activities, findWidget) {
        const lists = Array.isArray(activities) ? [activities] : [activities?.left ?? [], activities?.right ?? []]
        groups = lists.map(ids => ids.map(findWidget).filter(Boolean))
    }

    // Fill vacancies before moving a surviving activity. List order breaks
    // priority ties on startup, but reloading the list never evicts a live pair.
    function choose() {
        const available = active.slice()
        if (pinned && !available.includes(pinned)) available.unshift(pinned)
        if (usingShortcut && !secondary && available.includes(primary) && !pinned) return

        if (groups.length === 2) {
            const pair = groups.map(group => {
                const live = available.filter(item => group.includes(item))
                return live.includes(pinned) ? pinned : selected.find(item => live.includes(item)) ?? live[0]
            })
            // A single right-group reading normally moves to the left. While
            // pinned, keep its actual slot even if the other group changes.
            if (pinned && selected.includes(pinned)) {
                if (pair.indexOf(pinned) !== selected.indexOf(pinned)) pair.reverse()
                selected = pair
            } else selected = pair.filter(Boolean)
            return
        }
        const pair = [primary, secondary].map(item => available.includes(item) ? item : null)
        const waiting = available.filter(item => !pair.includes(item))
        for (let i = 0; i < pair.length; ++i) {
            if (!pair[i]) pair[i] = waiting.shift()
        }
        if (pinned && !pair.includes(pinned)) pair[1] = pinned
        selected = pinned ? pair : pair.filter(Boolean)
    }

    onActiveChanged: choose()
    onPinnedChanged: choose()
    // Hover can end during a fold. Finish changing the hit regions before
    // replacing a shortcut with the activity that arrived under the pointer.
    onUsingShortcutChanged: if (!usingShortcut && !secondary && active.length > 1) Qt.callLater(choose)

    function describe() {
        function side(item) {
            return {current: item?.spec.id ?? null, active: active.includes(item) ? [item.spec.id] : []}
        }
        return {
            left: side(primary),
            right: side(secondary),
            shortcut: shortcut?.label ?? null,
            failed: members.filter(item => item?.failed || (item?.spec.activity && !item.provider?.available)).map(item => item.spec.id),
            waiting: active.filter(item => !selected.includes(item)).map(item => item.spec.id)
        }
    }
}

// Place measured items without reparenting them. The same coordinates drive
// the painted surfaces, input regions and popup anchors.
function arrange(islands, widths, available, spacing) {
    const lanes = { left: [], center: [], right: [] }
    const surfaces = []
    const items = Object.create(null)
    let dynamic = null
    let total = 0
    for (const island of islands) {
        const members = island.widgets.filter(id => widths[id] > 0)
        if (!members.length) continue
        const padding = island.style.padding ?? 9
        const gap = island.style.gap ?? 0
        const width = members.reduce((sum, id) => sum + widths[id], 2 * padding) + (members.length - 1) * gap
        const surface = { id: island.id, shape: island.shape, style: island.style, members, width }
        if (island.dynamic) dynamic = { surface, activities: island.dynamic.activities }
        surfaces.push(surface)
        lanes[island.position].push(surface)
        total += width
    }

    // Give up space between groups before shrinking controls on a narrow screen.
    const gaps = Math.max(0, surfaces.length - 1)
    const gap = gaps ? Math.min(spacing, Math.max(2, Math.floor((available - total) / gaps))) : 0
    const scale = Math.min(1, available / Math.max(1, total + gaps * gap))
    const width = available / scale
    function span(lane) {
        return lane.reduce((sum, group) => sum + group.width, Math.max(0, lane.length - 1) * gap)
    }
    function place(lane, x) {
        for (const group of lane) {
            group.x = x
            let offset = x + (group.style.padding ?? 9)
            for (const id of group.members) {
                items[id] = offset
                offset += widths[id] + (group.style.gap ?? 0)
            }
            x += group.width + gap
        }
    }

    const left = span(lanes.left)
    const right = width - span(lanes.right)
    const center = span(lanes.center)
    const start = left ? left + gap : 0
    const end = right - center - (lanes.right.length ? gap : 0)
    place(lanes.left, 0)
    place(lanes.center, Math.max(start, Math.min(end, Math.round((width - center) / 2))))
    place(lanes.right, right)
    // Expand symmetrically into unused space, without feeding the animated
    // width back into placement or changing the scale of the row.
    if (dynamic) {
        const clock = dynamic.surface
        let room = Math.min(clock.x, width - clock.x - clock.width)
        for (const group of surfaces) {
            if (group === clock) continue
            const distance = group.x < clock.x ? clock.x - group.x - group.width
                                               : group.x - clock.x - clock.width
            room = Math.min(room, distance - gap)
        }
        dynamic.room = Math.max(0, room)
    }
    return { surfaces, items, scale, gap, dynamic }
}

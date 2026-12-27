// Place measured items without reparenting them. The same coordinates drive
// the painted surfaces, input regions and popup anchors.
function arrange(islands, widths, available, spacing, minimumClockWidth) {
    const lanes = { left: [], center: [], right: [] }
    const surfaces = []
    const items = Object.create(null)
    let dynamic = null
    let total = 0
    for (const island of islands) {
        const members = island.widgets.filter(id => widths[id] > 0)
        if (!members.length) continue
        // Reserve badge space before placement, even when both padding
        // settings are zero. Activity changes must never reflow the bar.
        const minimum = island.dynamic ? (minimumClockWidth - widths["bar.clock"]) / 2 : 0
        const padding = Math.max(minimum, island.style.padding ?? 0)
        const gap = island.style.gap ?? 0
        const width = members.reduce((sum, id) => sum + widths[id], 2 * padding) + (members.length - 1) * gap
        const surface = { id: island.id, shape: island.shape, style: island.style, members, width, padding }
        if (island.dynamic) dynamic = Object.assign({surface}, island.dynamic)
        surfaces.push(surface)
        lanes[island.position].push(surface)
        total += width
    }

    // Give up space between groups before shrinking controls on a narrow screen.
    // Size each half around the resting clock. Opening a panel never rescales the bar.
    const pivot = dynamic ? lanes.center.indexOf(dynamic.surface) : -1
    const before = lanes.center.slice(0, Math.max(0, pivot))
    let gap = spacing
    let required = 1
    function fit(space, used, gaps) {
        if (gaps) gap = Math.min(gap, Math.max(2, Math.floor((space - used) / gaps)))
    }
    if (dynamic) {
        const sides = [lanes.left.concat(before), lanes.center.slice(pivot + 1).concat(lanes.right)]
        const free = (available - dynamic.surface.width) / 2
        for (const side of sides) fit(free, span(side, 0), side.length)
        const longest = Math.max(...sides.map(side => span(side, gap) + (side.length ? gap : 0)))
        required = dynamic.surface.width + 2 * longest
        // Centre islands are packed against the clock. Only an open panel
        // may borrow the slack between the centre and the two outer lanes.
        const spare = Math.max(0, (available - required) / 2)
        dynamic.room = lanes.center.length === 1 ? spare : 0
        dynamic.panelRoom = dynamic.neighbors === "push" ? spare : dynamic.room
    } else {
        const gaps = Math.max(0, surfaces.length - 1)
        fit(available, total, gaps)
        required = total + gaps * gap
    }
    const scale = Math.min(1, available / Math.max(1, required))
    const width = available / scale
    function span(lane, space = gap) {
        return lane.reduce((sum, group) => sum + group.width, Math.max(0, lane.length - 1) * space)
    }
    function place(lane, x) {
        for (let i = 0; i < lane.length; ++i) {
            const group = lane[i]
            group.x = x
            group.side = lane === lanes.center && dynamic?.neighbors === "push" ? Math.sign(i - pivot) : 0
            let offset = x + group.padding
            for (const id of group.members) {
                items[id] = {x: offset, side: group.side}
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
    place(lanes.center, dynamic ? (width - dynamic.surface.width) / 2 - span(before) - (before.length ? gap : 0)
                               : Math.max(start, Math.min(end, Math.round((width - center) / 2))))
    place(lanes.right, right)
    return { surfaces, items, scale, gap, dynamic }
}

function visibleIds(skin, current, local, workspaces) {
    const mode = skin.visibility ?? "fixed"
    const count = skin.count ?? 5
    // Preserve Hyprland's groups of ten when switching to e.g. 11–15.
    const group = Math.max(10, count)
    const base = Math.floor((Math.max(1, current) - 1) / group) * group
    const ids = new Set()
    if (mode === "fixed") {
        for (let i = 1; i <= count; ++i) ids.add(base + i)
    }
    for (const ws of Object.values(local)) {
        if (ws.toplevels.values.length || ws.urgent) ids.add(ws.id)
    }
    if (mode === "dynamic" && (!current || ids.has(current))) {
        let next = base + 1
        while (ids.has(next) || workspaces.some(ws => ws.id === next && !local[next])) ++next
        ids.add(next)
    }
    if (current > 0) ids.add(current)
    return Array.from(ids).sort((a, b) => a - b)
}

function label(id, indicator, labels) {
    if (labels?.[id]) return labels[id]
    if (indicator === "kanji" && id < 100) {
        const digits = " 一二三四五六七八九"
        const tens = Math.floor(id / 10)
        return (tens > 1 ? digits[tens] : "") + (tens ? "十" : "") + (id % 10 ? digits[id % 10] : "")
    }
    if (indicator === "roman" && id < 4000) {
        let result = ""
        for (const [n, letters] of [[1000,"M"], [900,"CM"], [500,"D"], [400,"CD"], [100,"C"],
            [90,"XC"], [50,"L"], [40,"XL"], [10,"X"], [9,"IX"], [5,"V"], [4,"IV"], [1,"I"]]) {
            while (id >= n) {
                result += letters
                id -= n
            }
        }
        return result
    }
    return String(id)
}

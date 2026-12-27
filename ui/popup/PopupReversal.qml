import QtQuick
import ".."

// Only a change of direction needs a new path. Keep the two axes on one
// clock so the fold, content fade and return to the bar reverse together.
NumberAnimation {
    id: turn
    target: turn
    property: "progress"
    from: 0; to: 1
    easing.type: Easing.Linear

    property real progress: 0
    property var segment: null
    property var frame: null
    readonly property bool active: frame !== null
    onProgressChanged: if (segment) {
        frame = {fold: position(segment.fold), dock: position(segment.dock)}
    }
    onFinished: clear()

    function clear() {
        stop()
        frame = null
        segment = null
    }

    // Recover dy/dx at the displayed position on a monotone Qt easing
    // curve. This also works when frames were skipped before the click.
    function slope(value, curve) {
        if (value <= 0 || value >= 1) return 0
        const [x1, y1, x2, y2] = curve
        let lo = 0, hi = 1
        for (let i = 0; i < 16; ++i) {
            const t = (lo + hi) / 2, r = 1 - t
            const y = 3 * r * r * t * y1 + 3 * r * t * t * y2 + t * t * t
            if (y < value) lo = t
            else hi = t
        }
        const t = (lo + hi) / 2, r = 1 - t
        const derivative = (a, b) => r * r * a + 2 * r * t * (b - a) + t * t * (1 - b)
        return derivative(y1, y2) / derivative(x1, x2)
    }

    function position(axis) {
        const t = progress, r = 1 - t
        return axis.start + axis.delta * t * t * (3 - 2 * t) + axis.tangent * t * r * r * r
    }

    // Differentiate the current path when another click interrupts the turn.
    function velocity(axis) {
        const t = progress, r = 1 - t
        return (6 * axis.delta * t * r + axis.tangent * r * r * (1 - 4 * t)) / segment.ms
    }

    function reverse(opening, fold, dock, speed) {
        if (fold === dock && (fold === 0 || fold === 1)) {
            if (active) clear()
            return
        }
        const goal = opening ? 1 : 0
        const distance = Math.max(Math.abs(goal - fold), Math.abs(goal - dock))
        const ms = Style.popupReversalMs(distance)
        function axis(start, previous, curve, openMs) {
            const v = previous ? velocity(previous)
                : opening ? -slope(1 - start, curve) / Style.popupCloseMs : slope(start, curve) / openMs
            // The carry term peaks at 27/256. Limit it to the space left
            // behind the panel, and use a monotone tangent toward the goal.
            const tangent = Math.max(-(opening ? 9 : 3) * start,
                                     Math.min((opening ? 3 : 9) * (1 - start), v * ms))
            return {start, delta: goal - start, tangent}
        }
        stop()
        segment = {
            ms,
            fold: axis(fold, segment?.fold, Style.popupFoldEase, Style.popupOpenMs),
            dock: axis(dock, segment?.dock, opening ? Style.popupReturnEase : Style.popupDockEase, Style.popupDockMs)
        }
        frame = {fold, dock}
        duration = Math.max(1, Math.round(ms * speed))
        start()
    }
}

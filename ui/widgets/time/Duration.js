function two(value) {
    return String(value).padStart(2, "0")
}

function clock(seconds, showHours = false) {
    const hours = Math.floor(seconds / 3600)
    return (hours || showHours ? two(hours) + ":" : "") + two(Math.floor(seconds / 60) % 60) + ":" + two(seconds % 60)
}

function stopwatch(ms) {
    return clock(Math.floor(ms / 1000)) + "." + two(Math.floor(ms / 10) % 100)
}

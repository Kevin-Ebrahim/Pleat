// All instants and wall readings are minutes since the Unix epoch.
function offset(city, instant) {
    const rules = city.rules
    for (let i = rules.length - 1; i > 0; --i)
        if (instant >= rules[i][0]) return rules[i][1]
    return rules[0][1]
}

function wall(city, instant) { return instant + offset(city, instant) }

function resolve(city, reading, near) {
    // Keep the nearest occurrence of a repeated hour. In a spring gap
    // advance by the length of the gap.
    let match = Infinity, next = -Infinity
    for (const rule of city.rules) {
        const candidate = reading - rule[1]
        if (wall(city, candidate) === reading && Math.abs(candidate - near) < Math.abs(match - near))
            match = candidate
        next = Math.max(next, candidate)
    }
    return isFinite(match) ? match : next
}

function two(n) { return n < 10 ? "0" + n : String(n) }

function format(reading, twelve) {
    const hour = Math.floor(reading / 60) % 24
    return (twelve ? hour % 12 || 12 : two(hour)) + ":" + two(reading % 60)
        + (twelve ? hour < 12 ? " AM" : " PM" : "")
}

function utc(minutes, pad = true) { return "UTC" + isoOffset(minutes, pad) }

function isoOffset(minutes, pad = true) {
    const h = Math.floor(Math.abs(minutes) / 60)
    const m = Math.abs(minutes) % 60
    return (minutes < 0 ? "-" : "+") + (pad ? two(h) : h) + ":" + two(m)
}

function duration(minutes) {
    const h = Math.floor(Math.abs(minutes) / 60)
    const m = Math.abs(minutes) % 60
    return [h ? h + "h" : "", m || !h ? m + "m" : ""].filter(Boolean).join(" ")
}

function difference(reading, home) {
    const delta = reading - home
    const day = Math.floor(reading / 1440) - Math.floor(home / 1440)
    return (day > 1 ? "In 2 days · " : day < -1 ? "2 days ago · "
        : day > 0 ? "Tomorrow · " : day < 0 ? "Yesterday · " : "")
        + (!delta ? "Same time" : duration(delta) + (delta < 0 ? " behind" : " ahead"))
}

function sharedHours(cities, day, twelve) {
    if (cities.length < 2) return ""
    const start = resolve(cities[0], day + 540, day)
    const end = resolve(cities[0], day + 1020, day)
    let first = -1, last = -1
    for (let t = start; t < end; t += 15) {
        if (cities.every(city => {
            const m = wall(city, t) % 1440
            return m >= 540 && m < 1020
        })) {
            if (first < 0) first = t
            last = t + 15
        } else if (first >= 0) break
    }
    return first < 0 ? "No shared hours"
        : "Shared " + format(wall(cities[0], first), twelve) + "–" + format(wall(cities[0], last), twelve)
}

// NOAA fractional-year approximation, angles in radians.
const rad = Math.PI / 180
function sun(instant) {
    const year = new Date(instant * 60000).getUTCFullYear()
    const start = Date.UTC(year, 0, 1)
    const g = 2 * Math.PI * ((instant - 720) * 60000 - start) / (Date.UTC(year + 1, 0, 1) - start)
    const equation = 229.18 * (0.000075 + 0.001868 * Math.cos(g) - 0.032077 * Math.sin(g)
        - 0.014615 * Math.cos(2*g) - 0.040849 * Math.sin(2*g))
    const declination = 0.006918 - 0.399912 * Math.cos(g) + 0.070257 * Math.sin(g)
        - 0.006758 * Math.cos(2*g) + 0.000907 * Math.sin(2*g)
        - 0.002697 * Math.cos(3*g) + 0.00148 * Math.sin(3*g)
    return {equation, declination}
}

function daylight(city, day) {
    if (!city.point) return null
    const latitude = city.point[0] * rad
    const midday = resolve(city, day + 720, day)
    const solar = sun(midday)
    const cosine = (Math.cos(90.833 * rad) - Math.sin(latitude) * Math.sin(solar.declination))
        / (Math.cos(latitude) * Math.cos(solar.declination))
    if (cosine >= 1) return {start: 0, end: 0, label: "Polar night"}
    if (cosine <= -1) return {start: 0, end: 1440, label: "Midnight sun"}
    const noon = midday + ((720 - 4 * city.point[1] - solar.equation - midday % 1440 + 2160) % 1440 - 720)
    const span = 4 * Math.acos(cosine) / rad
    return {start: Math.round(wall(city, noon - span)) - day, end: Math.round(wall(city, noon + span)) - day}
}

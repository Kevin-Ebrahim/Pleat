.import "Land.js" as Land
.import "WorldTime.js" as Time

const rad = Math.PI / 180

function vector(lat, lon) {
    const r = Math.cos(lat * rad)
    return [r * Math.sin(lon * rad), Math.sin(lat * rad), r * Math.cos(lon * rad)]
}

function terrain() {
    const dots = [], lines = []
    for (const band of Land.bands) {
        for (let i = 2; i < band.length; i += 2) {
            for (let col = band[i]; col <= band[i+1]; ++col)
                dots.push(vector(band[0], (col + 0.5) * 360 / band[1] - 180))
        }
    }
    for (let lat = -60; lat <= 60; lat += 30) {
        const line = []
        for (let lon = -180; lon <= 180; lon += 5) line.push(vector(lat, lon))
        lines.push(line)
    }
    for (let lon = -180; lon < 180; lon += 30) {
        const line = []
        for (let lat = -90; lat <= 90; lat += 5) line.push(vector(lat, lon))
        lines.push(line)
    }
    return {dots, lines}
}

// Rotate geographic unit vectors into view space. Positive z faces the viewer.
function camera(lat, lon) {
    const a = Math.cos(lat * rad), b = Math.sin(lat * rad)
    const c = Math.cos(lon * rad), d = Math.sin(lon * rad)
    return function(v) {
        const z = v[0]*d + v[2]*c
        return [v[0]*c - v[2]*d, z*b - v[1]*a, z*a + v[1]*b]
    }
}

function locations(cities) {
    const result = []
    for (const id in cities) {
        const point = cities[id].point
        if (point) result.push({id, position: vector(point[0], point[1])})
    }
    return result
}

function pins(locations, project, radius) {
    const result = []
    for (const city of locations) {
        const p = project(city.position)
        if (p[2] > 0) result.push({id: city.id, x: p[0]*radius, y: p[1]*radius})
    }
    return result
}

function nearest(points, x, y, saved) {
    let best = 12, id = ""
    for (const p of points) {
        const dist = Math.hypot(p.x - x, p.y - y) - (saved.includes(p.id) ? 3 : 0)
        if (dist < best) {
            id = p.id
            best = dist
        }
    }
    return id
}

function circle(ctx, x, y, radius) {
    ctx.beginPath()
    ctx.arc(x, y, radius, 0, Math.PI * 2, false)
    ctx.fill()
}

function draw(ctx, size, radius, colors, map, project, instant, points) {
    ctx.clearRect(0, 0, size, size)
    ctx.save()
    ctx.translate(size / 2, size / 2)
    ctx.fillStyle = Qt.alpha(colors.accent, 0.14)
    circle(ctx, 0, 0, radius)
    ctx.save()
    ctx.clip()
    ctx.strokeStyle = Qt.alpha(colors.ink, 0.10)
    ctx.beginPath()
    for (const line of map.lines) {
        let drawing = false
        for (const v of line) {
            const p = project(v)
            if (p[2] > 0) {
                if (drawing) ctx.lineTo(p[0]*radius, p[1]*radius)
                else ctx.moveTo(p[0]*radius, p[1]*radius)
            }
            drawing = p[2] > 0
        }
    }
    ctx.stroke()
    ctx.fillStyle = Qt.alpha(colors.ink, 0.65)
    for (const v of map.dots) {
        const p = project(v)
        if (p[2] < 0) continue
        const r = (0.48 + 0.8*p[2]) * radius / 140
        ctx.fillRect(p[0]*radius - r, p[1]*radius - r, r*2, r*2)
    }

    // In sun-aligned coordinates the terminator projects to half an ellipse.
    const solar = Time.sun(instant)
    const sun = project(vector(solar.declination / rad, (720 - instant % 1440 - solar.equation) / 4))
    ctx.rotate(Math.atan2(sun[1], sun[0]))
    ctx.beginPath()
    ctx.arc(0, 0, radius, Math.PI / 2, 3 * Math.PI / 2, false)
    for (let i = -90; i <= 90; i += 3)
        ctx.lineTo(-sun[2] * radius * Math.cos(i*rad), radius * Math.sin(i*rad))
    ctx.fillStyle = Qt.alpha(colors.paper, 0.60)
    ctx.fill()
    ctx.restore()
    ctx.strokeStyle = Qt.alpha(colors.accent, 0.45)
    ctx.beginPath()
    ctx.arc(0, 0, radius, 0, 2*Math.PI, false)
    ctx.stroke()
    for (const p of points) {
        ctx.fillStyle = Qt.alpha(colors.ink, 0.68)
        circle(ctx, p.x, p.y, 1.5)
    }
    ctx.restore()
}

function drawHighlights(ctx, size, colors, points, saved, selected, hovered) {
    ctx.clearRect(0, 0, size, size)
    ctx.save()
    ctx.translate(size / 2, size / 2)
    // Paint each halo once, with the hovered pin above its neighbours.
    const highlights = saved.filter(id => id !== selected && id !== hovered)
    if (selected && selected !== hovered) highlights.push(selected)
    if (hovered) highlights.push(hovered)
    for (const id of highlights) {
        const p = points.find(pin => pin.id === id)
        if (!p) continue
        const active = id === selected || id === hovered
        if (active) {
            ctx.fillStyle = Qt.alpha(colors.accent, 0.42)
            circle(ctx, p.x, p.y, 11)
        }
        ctx.fillStyle = colors.paper
        circle(ctx, p.x, p.y, active ? 7 : 5)
        ctx.fillStyle = id === hovered ? colors.ink : colors.accent
        circle(ctx, p.x, p.y, active ? 5 : 3.5)
    }
    ctx.restore()
}

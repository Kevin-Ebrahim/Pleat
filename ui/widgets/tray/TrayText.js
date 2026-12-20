function line(value) {
    return (value || "").trim().replace(/\s+/g, " ")
}

// Tray tooltips can contain formatting. Keep app data out of Qt's rich text renderer.
function tooltip(value) {
    const entities = {amp: "&", lt: "<", gt: ">", quot: '"', apos: "'", nbsp: " "}
    return (value || "")
        .replace(/<\/?(?:br|p|div)\b[^>]*>/gi, "\n")
        .replace(/<\/?(?:b|strong|i|em|u|s|a|span|small|big|tt|code|img)\b[^>]*>/gi, "")
        .replace(/&(amp|lt|gt|quot|apos|nbsp|#\d+|#x[\da-fA-F]+);/g, (match, key) => {
            if (key[0] !== "#") return entities[key]
            const code = key[1] === "x" ? parseInt(key.slice(2), 16) : Number(key.slice(1))
            return code > 0 && code <= 0x10ffff && !(code >= 0xd800 && code <= 0xdfff)
                ? String.fromCodePoint(code) : match
        }).trim()
}

function title(item) {
    return line(tooltip(item?.title)) || line(tooltip(item?.tooltipTitle)) || line(item?.id)
}

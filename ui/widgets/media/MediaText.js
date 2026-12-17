.pragma library

function clean(value) {
    return typeof value === "string" ? value.trim().replace(/\s+/g, " ") : ""
}

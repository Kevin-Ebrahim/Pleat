// Sort each batch of discoveries without moving existing rows under the pointer.
// Opening a fresh panel sorts the whole list again.
function update(previous, available, compare) {
    const live = new Set(available)
    const known = new Set(previous)
    const kept = previous.filter(entry => live.has(entry))
    const added = available.filter(entry => !known.has(entry))
    if (!added.length && kept.length === previous.length) return previous
    return kept.concat(added.sort(compare))
}

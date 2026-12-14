.pragma library

// Two panel loaders can overlap during a crossfade. Only the last panel
// releasing a device should restore the setting it had before Pleat opened.
const scans = new Map()

function acquire(device) {
    let scan = scans.get(device)
    if (!scan) {
        scan = {users: 0, previous: device.scannerEnabled}
        scans.set(device, scan)
        device.scannerEnabled = true
    }
    ++scan.users
    return function() {
        if (--scan.users > 0) return
        scans.delete(device)
        if (device) device.scannerEnabled = scan.previous
    }
}

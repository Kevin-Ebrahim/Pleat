pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

// Only the viewer owns a player. Grids share a small, memory-only set of
// first frames, including across popup closes and changes of page.
QtObject {
    id: root
    readonly property var frames: new Map()
    signal available(string key, var frame)
    property var queue: []
    property var busy: new Set()

    function key(entry) {
        return entry.value + ":" + entry.revision
    }

    function request(entry, priority = false) {
        const id = key(entry)
        if (frames.has(id) || busy.has(id)) return
        queue = queue.filter(item => key(item) !== id)
        // Bound speculative work when a fling moves past many rows.
        if (priority) queue.unshift(entry)
        else queue.push(entry)
        if (queue.length > 12) queue.splice(priority ? 12 : 0, 1)
        Qt.callLater(pump)
    }

    function pump() {
        for (const worker of [first, second]) {
            if (!queue.length || worker.running) continue
            const entry = queue.shift()
            worker.idKey = key(entry)
            busy.add(worker.idKey)
            worker.command = ["timeout", "6", "sh", "-c",
                'ffmpeg -nostdin -hide_banner -protocol_whitelist file,pipe -threads 1 -i "$1" '
                + '-map 0:v:0 -frames:v 1 -filter_threads 1 -vf scale=320:240:force_original_aspect_ratio=decrease '
                + '-threads 1 -c:v mjpeg -f image2pipe - | base64 -w0', "poster", entry.value]
            worker.running = true
        }
    }

    readonly property Worker first: Worker {}
    readonly property Worker second: Worker {}
    component Worker: Process {
        id: job
        property string idKey
        stdout: StdioCollector { id: jpeg }
        stderr: StdioCollector { id: details }
        onExited: code => {
            const match = details.text.match(/Duration: (\d+):(\d+):(\d+)/)
            const duration = match ? (Number(match[1]) * 60 + Number(match[2])) + ":" + match[3] : ""
            const image = !code && jpeg.text ? "data:image/jpeg;base64," + jpeg.text : ""
            const frame = {image, duration}
            if (root.frames.size >= 48) root.frames.delete(root.frames.keys().next().value)
            root.frames.set(job.idKey, frame)
            root.available(job.idKey, frame)
            root.busy.delete(job.idKey)
            Qt.callLater(root.pump)
        }
    }
}

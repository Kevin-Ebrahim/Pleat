import QtQuick
import Quickshell
import Quickshell.Io
import "@OMARCHY_OSD@" as Stock

Stock.Osd {
    id: root
    property var sending: null
    property var pending: null

    // The registry can enable a panel before its QML has loaded.
    IpcHandler {
        target: "pleat.osd"
        function ping(): string { return "ok" }
    }

    function open(payloadJson) {
        let p
        try {
            p = JSON.parse(payloadJson || "{}")
        } catch (e) { return }
        if (!p) return
        const meter = ["volume-high", "volume-muted", "brightness"].includes(p.icon)
            && !p.message && String(p.max ?? 100) === "100"
            && /^(100|[0-9]{1,2})$/.test(String(p.value))
        const microphone = ["microphone", "microphone-muted"].includes(p.icon)
            && p.message && !String(p.value ?? "")
        if (!meter && !microphone) {
            close()
            stock(p)
            return
        }
        // Omarchy uses the muted icon for zero volume too.
        p.kind = microphone || p.icon === "brightness" ? p.icon
            : p.icon === "volume-muted" && Number(p.value) > 0 ? "muted" : "audio"
        if (relay.running) {
            // Keep only the latest repeat while the IPC client is busy.
            pending = p
        } else {
            send(p)
        }
    }

    function close() {
        sending = null
        pending = null
        opened = false
    }

    function stock(p) {
        show(p.icon || "", p.message || "", String(p.value ?? ""), String(p.max ?? 100),
             p.progressText || "", String(p.duration ?? 1200))
    }

    FileView {
        id: route
        readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") || ""
        path: runtime ? runtime + "/pleat-osd-" + encodeURIComponent(Quickshell.env("WAYLAND_DISPLAY")) : ""
        printErrors: false
        blockAllReads: true
    }

    function send(p) {
        route.reload()
        const instance = route.text().split(" ")[1]
        if (!instance) {
            stock(p)
            return
        }
        sending = p
        // A stalled bar can still receive the request after the IPC client times out.
        const timeoutMs = 250
        relay.exec(["timeout", "-k", "0.1", String(timeoutMs / 1000),
                    "qs", "ipc", "--id", instance, "call", "pleat", "showOsd",
                    p.kind, String(p.value || 0), String(Date.now() + timeoutMs)])
    }

    Process {
        id: relay
        stdout: StdioCollector { id: reply }
        onExited: code => {
            const last = root.sending
            const next = root.pending
            root.sending = root.pending = null
            if (last && (code !== 0 || reply.text.trim() !== "shown")) {
                if (!next || next.icon === last.icon) root.stock(next ?? last)
            } else if (last) {
                root.opened = false
            }
            if (next) root.send(next)
        }
    }
}

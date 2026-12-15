pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

QtObject {
    id: root
    property string address: ""
    property string card: ""
    property string current: ""
    property var options: []
    property string requested: ""
    property string targetAddress: ""
    property string rejectedAddress: ""
    property bool stale: false
    property bool unavailable: false
    readonly property bool pending: !!requested

    onAddressChanged: {
        card = current = ""
        options = []
        unavailable = false
        if (address) Qt.callLater(refresh)
    }
    function refresh() {
        if (address && !pending && !probe.running && !unavailable) probe.running = true
    }

    // A headset can expose several codecs for each mode. Use the active
    // codec, or the highest-priority available one when switching modes.
    function modes(device) {
        const choices = []
        for (const [id, profile] of Object.entries(device.profiles ?? {})) {
            if ([false, "no"].includes(profile.available)) continue
            const key = id.replace(/_/g, "-")
            const music = /^a2dp-sink($|-)/.test(key)
            if (!music && !/^(headset-head-unit|handsfree-head-unit|hfp-hf|hsp-hs)($|-)/.test(key)) continue
            const index = music ? 0 : 1
            const old = choices[index]
            const priority = id === device.active_profile ? Infinity : Number(profile.priority ?? 0)
            if (!old || old.priority < priority)
                choices[index] = {id, priority, label: music ? "Music" : "Headset + mic",
                                  icon: music ? "󰋋" : "󰍬", fallback: music ? "♫" : "Mic"}
        }
        return choices.filter(Boolean).map(({id, label, icon, fallback}) => ({id, label, icon, fallback}))
    }

    function cardFor(cards, address) {
        if (!Array.isArray(cards) || !address) return null
        const name = "bluez_card." + address.replace(/:/g, "_")
        return cards.find(c => c.name?.toLowerCase() === name.toLowerCase()
            || c.properties?.["api.bluez5.address"]?.toLowerCase() === address.toLowerCase())
    }

    function choose(index) {
        const option = options[index]
        if (pending || !card || !option || option.id === current) return
        rejectedAddress = ""
        stale = probe.running
        targetAddress = address
        requested = option.id
        change.exec(["timeout", "6", "pactl", "set-card-profile", card, requested])
    }
    property Process change: Process {
        onExited: code => {
            if (code !== 0) {
                root.rejectedAddress = root.targetAddress
                root.requested = ""
            }
            if (!root.probe.running && (root.pending || root.address)) root.probe.running = true
        }
    }
    property Process probe: Process {
        command: ["timeout", "3", "pactl", "-f", "json", "list", "cards"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            if (root.stale) {
                root.stale = false
                if (!root.change.running) Qt.callLater(() => root.probe.running = true)
                return
            }
            root.unavailable = code === 127
            let cards
            try { cards = code === 0 ? JSON.parse(output.text) : null }
            catch (error) { cards = null }

            // The panel may have closed or moved to another headset.
            if (root.pending) {
                const target = root.cardFor(cards, root.targetAddress)
                if (target?.active_profile !== root.requested) root.rejectedAddress = root.targetAddress
                root.requested = ""
            }
            const device = root.cardFor(cards, root.address)
            root.card = device?.name ?? ""
            root.current = device?.active_profile ?? ""
            const next = device ? root.modes(device) : []
            if (JSON.stringify(next) !== JSON.stringify(root.options)) root.options = next
        }
    }
}

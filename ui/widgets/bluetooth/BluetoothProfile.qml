pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../.."

PanelSelector {
    id: root
    required property string address
    property string card: ""
    property string current: ""
    property string requested: ""
    property bool rejected: false
    property bool stale: false
    property var options: []
    height: 35
    enabled: visible && !pending
    pending: !!requested
    model: options
    textRole: "label"
    selectedIndex: options.findIndex(p => p.id === current)
    displayText: options[selectedIndex]?.label ?? ""
    alignRight: true
    menuWidth: Math.min(width, 240)
    tintSelection: true
    Accessible.name: "Audio profile"
    Accessible.description: displayText
    contentItem: Item {
        Text {
            id: title
            anchors.verticalCenter: parent.verticalCenter
            text: root.rejected ? "Change failed" : "Audio profile"
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.rejected ? Style.config.theme.palette.red : root.tones.muted
        }
        Text {
            anchors.left: title.right
            anchors.leftMargin: 8
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            text: root.displayText || "Select"
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 11
            textFormat: Text.PlainText
            font.family: root.tones.family
            font.pixelSize: 13
            color: root.tones.ink
        }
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

    function readCards(text) {
        let cards
        try { cards = JSON.parse(text) } catch (error) { return null }
        if (!Array.isArray(cards) || !address) return null
        const name = "bluez_card." + address.replace(/:/g, "_")
        return cards.find(c => c.name?.toLowerCase() === name.toLowerCase()
            || c.properties?.["api.bluez5.address"]?.toLowerCase() === address.toLowerCase())
    }

    function choose(index) {
        const option = options[index]
        if (!enabled || !card || !option || option.id === current) return
        rejected = false
        stale = probe.running
        requested = option.id
        change.command = ["timeout", "6", "pactl", "set-card-profile", card, requested]
        change.running = true
    }
    onActivated: index => choose(index)
    Process {
        id: change
        onExited: code => {
            if (code !== 0) {
                root.rejected = true
                root.requested = ""
            }
            if (!probe.running) probe.running = true
        }
    }
    Process {
        id: probe
        command: ["timeout", "3", "pactl", "-f", "json", "list", "cards"]
        stdout: StdioCollector { id: output }
        onExited: code => {
            // Ignore a refresh that started before a profile change.
            if (root.stale) {
                root.stale = false
                if (!change.running) Qt.callLater(() => probe.running = true)
                return
            }
            if (code === 127) poll.stop()
            const device = code === 0 ? root.readCards(output.text) : null
            root.card = device?.name ?? ""
            root.current = device?.active_profile ?? ""
            if (root.requested) {
                root.rejected = root.requested !== root.current
                root.requested = ""
            }
            const next = device ? root.modes(device) : []
            if (JSON.stringify(next) !== JSON.stringify(root.options)) root.options = next
        }
    }
    Timer {
        id: poll
        interval: 3000
        repeat: true
        triggeredOnStart: true
        running: true
        onTriggered: if (!root.down && !root.pending && !probe.running) probe.running = true
    }
}

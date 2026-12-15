pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io

Item {
    id: root
    required property var device
    required property var connection
    readonly property string iface: enabled && device ? device.name : ""
    property string address: ""
    property string gateway: ""
    property string uuid: ""
    readonly property bool identityKnown: !connection || !!uuid
    function isActive(id) { return !!connection && !!uuid && uuid === id }

    property int frequency: 0
    property string speed: ""
    readonly property string band: frequency >= 5925 ? "6 GHz" : frequency >= 4900 ? "5 GHz"
        : frequency >= 2400 ? "2.4 GHz" : ""
    property var profiles: []
    property bool profilesFailed: false
    readonly property bool scanning: scan.running
    signal scanFailed()
    signal identityChecked(bool valid)
    property bool checking: false

    function verifyIdentity() {
        checking = true
        // A poll started before confirmation cannot authorize a deletion.
        ip.read(true)
    }

    // Invalidate pending replies even if we reconnect on the same interface.
    property int generation: 0
    function reset() {
        ++generation
        if (checking) {
            checking = false
            identityChecked(false)
        }
        address = gateway = uuid = speed = ""
        frequency = 0
        pending.restart()
    }
    Timer { id: pending; interval: 0; onTriggered: root.refresh() }
    onConnectionChanged: reset()
    onIfaceChanged: {
        profiles = []
        reset()
    }
    function refreshProfiles() {
        if (iface) saved.read()
    }
    function refresh() {
        refreshProfiles()
        readLink()
    }
    function readLink() {
        if (!iface || !connection) return
        if (!checking) ip.read()
        radio.read()
    }
    Timer {
        interval: 3000
        running: !!root.iface && !!root.connection
        repeat: true
        onTriggered: root.readLink()
    }

    component Probe: Process {
        id: probe
        required property var args
        property int revision
        property bool again
        signal result(string output, bool success)
        function read(fresh = false) {
            if (running) {
                if (fresh) revision = -1
                again = true
                return
            }
            again = false
            revision = root.generation
            command = ["timeout", "3", ...args]
            running = true
        }
        stdout: StdioCollector { id: response }
        onExited: code => {
            if (revision === root.generation) result(code === 0 ? response.text : "", code === 0)
            if (again && root.iface && (probe === saved || root.connection || (probe === ip && root.checking))) read()
        }
    }
    Probe {
        id: ip
        args: ["nmcli", "-t", "-f", "GENERAL.CON-UUID,IP4.ADDRESS,IP4.GATEWAY", "device", "show", root.iface]
        onResult: (output, success) => {
            root.address = output.match(/^IP4\.ADDRESS\[1\]:([\d.]+)/m)?.[1] ?? ""
            root.gateway = output.match(/^IP4\.GATEWAY:([\d.]+)/m)?.[1] ?? ""
            root.uuid = output.match(/^GENERAL\.CON-UUID:([\da-f-]{36})$/mi)?.[1] ?? ""
            if (root.checking) {
                root.checking = false
                const disconnected = /^GENERAL\.CON-UUID:(?:--)?$/m.test(output)
                root.identityChecked(success && (root.connection ? !!root.uuid : disconnected))
            }
        }
    }
    Probe {
        id: radio
        // The AP's advertised maximum is not the negotiated transmit rate.
        args: ["iw", "dev", root.iface, "link"]
        onResult: output => {
            root.frequency = Number(output.match(/^\s*freq:\s*(\d+)/m)?.[1] ?? 0)
            const rate = output.match(/^\s*tx bitrate:\s*([\d.]+)\s+([KMG])Bit\/s/im)
            root.speed = rate ? Number(rate[1]) + " " + rate[2] + "bit/s" : ""
        }
    }
    Probe {
        id: saved
        args: ["nmcli", "-t", "-e", "no", "-f", "UUID,TYPE,NAME", "connection", "show"]
        onResult: (output, success) => {
            const entries = []
            for (const line of output.split("\n")) {
                const match = line.match(/^([\da-f-]{36}):(?:802-11-wireless|wifi):(.+)$/i)
                if (match) entries.push({uuid: match[1], name: match[2]})
            }
            root.profilesFailed = !success
            if (entries.length !== root.profiles.length || entries.some((item, i) =>
                    item.uuid !== root.profiles[i].uuid || item.name !== root.profiles[i].name))
                root.profiles = entries
        }
    }

    function rescan() {
        if (!iface || scanning) return
        // Request the refreshed list so the spinner lasts until the scan completes.
        scan.command = ["timeout", "12", "nmcli", "-g", "IN-USE", "device", "wifi", "list",
                        "ifname", iface, "--rescan", "yes"]
        scan.iface = iface
        scan.running = true
    }
    Process {
        id: scan
        property string iface
        onExited: code => {
            if (iface !== root.iface) return
            if (code !== 0) root.scanFailed()
            root.refresh()
        }
    }
}

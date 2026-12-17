pragma ComponentBehavior: Bound
import QtQuick
import "../.."

ProfileSelector {
    id: root
    required property string address
    required property BluetoothProfileState profiles
    options: profiles.options
    rejected: !!address && profiles.rejectedAddress === address
    Binding {
        target: root.profiles
        property: "address"
        value: root.address
        Component.onDestruction: when = false
    }
    Timer {
        interval: 3000
        repeat: true
        running: !root.down && !root.pending && !root.profiles.unavailable
        onTriggered: root.profiles.refresh()
    }
    onActivated: index => { if (enabled) profiles.choose(index) }
    enabled: visible && !pending
    pending: profiles.pending
    selectedIndex: options.findIndex(p => p.id === profiles.current)
    title: "Audio profile"
    readonly property string displayedId: pending && profiles.targetAddress === address ? profiles.requested : profiles.current
    displayText: options.find(p => p.id === displayedId)?.label ?? "Select"
}

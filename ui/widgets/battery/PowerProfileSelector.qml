pragma ComponentBehavior: Bound
import QtQuick
import "../.."

ProfileSelector {
    required property PowerProfileState power
    pending: !!power.requested
    readonly property var profile: pending ? power.options.find(option => option.value === power.requested)
                                           : power.options[selectedIndex]
    options: power.options
    selectedIndex: power.options.findIndex(option => option.value === power.current)
    enabled: !!profile && !power.busy
    onActivated: index => power.choose(power.options[index].value)
    title: "Power profile"
    rejected: !!power.failedProfile && !pending
    description: pending && profile ? "Applying " + profile.label : power.message || profile?.label || ""
    displayText: profile?.label || power.message
    icon: profile?.icon ?? ""
    fallback: profile?.fallback ?? ""
    menuWidth: 195
}

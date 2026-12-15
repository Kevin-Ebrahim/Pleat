pragma ComponentBehavior: Bound
import QtQuick
import "../.."

PanelSelector {
    id: root
    required property PowerProfileState power
    pending: !!power.requested
    readonly property var profile: pending ? power.options.find(option => option.value === power.requested)
                                           : power.options[selectedIndex]
    model: power.options
    textRole: "label"
    selectedIndex: power.options.findIndex(option => option.value === power.current)
    enabled: !!profile && !power.busy
    onActivated: index => power.choose(power.options[index].value)
    Accessible.name: "Power profile"
    Accessible.description: pending && profile ? "Applying " + profile.label : power.message || profile?.label || ""
    height: 35
    padding: 5
    alignRight: true
    menuWidth: Math.min(195, width)
    tintSelection: true
    contentItem: Item {
        Text {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, value.x - 4)
            elide: Text.ElideRight
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.tones.muted
            text: root.power.failedProfile && !root.pending ? "Change failed"
                : width < 96 ? "Profile" : "Power profile"
        }
        Row {
            id: value
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                visible: !!root.profile
                icon: root.profile?.icon ?? ""
                fallback: root.profile?.fallback ?? ""
                family: root.tones.family
                tint: root.tones.accent
                size: 16
            }
            Text {
                font.family: root.tones.family
                font.pixelSize: root.width < 265 ? 12 : 13
                color: root.profile && !root.pending ? root.tones.ink : root.tones.muted
                text: root.profile?.label || root.power.message
            }
        }
    }
}

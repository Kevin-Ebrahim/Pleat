pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    required property bool panelOpen
    readonly property MicrophoneFeed feed: MicrophoneFeed {}
    readonly property var single: feed.inputs.length === 1 ? feed.inputs[0] : null
    readonly property string liveIcon: "󰍬"
    readonly property string mutedIcon: "󰍭"
    active: feed.inputs.length > 0
    symbol: feed.muted ? mutedIcon : liveIcon
    data: ({running: active, muted: feed.muted, inputs: feed.inputs.length})
    indicatorPriority: 1
    activityIndicatorWidth: 50
    activityIndicator: Component {
        Item {
            id: face
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                choices: root.iconChoices
                fallback: root.feed.muted ? "×" : root.fallback
                family: root.tones.family
                size: 18
                tint: root.tint
            }
            MicrophoneWave {
                visible: face.width >= root.activityIndicatorWidth && !root.panelOpen
                anchors.right: parent.right
                width: 26; height: parent.height
                feed: root.feed
                ink: root.feed.muted ? root.tones.muted : root.tint
                motionEnabled: root.tones.motionEnabled
            }
            Text {
                visible: face.width >= root.activityIndicatorWidth && root.panelOpen
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                font.family: root.tones.family
                font.pixelSize: 13
                font.bold: true
                color: root.tint
                text: "Mic"
            }
        }
    }
    activityShortcut: ActivityShortcut {
        opensPanel: !root.single
        label: opensPanel ? "Manage microphones" : root.feed.muted ? "Unmute microphone" : "Mute microphone"
        icon: opensPanel ? "󰅀" : root.feed.muted ? root.liveIcon : root.mutedIcon
        fallback: opensPanel ? "⌄" : root.feed.muted ? "On" : "Off"
        tinted: true
        onActivated: root.feed.toggle(root.single)
    }
    panel: Component { MicrophonePanel { capture: root } }
    compactPanel: panel
}

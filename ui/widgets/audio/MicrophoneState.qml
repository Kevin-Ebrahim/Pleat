pragma ComponentBehavior: Bound
import QtQuick
import "../.."

WidgetState {
    id: root
    required property bool panelOpen
    readonly property MicrophoneFeed feed: MicrophoneFeed {}
    readonly property var single: feed.inputs.length === 1 ? feed.inputs[0] : null
    active: feed.inputs.length > 0
    highlighted: active && !feed.muted
    iconColor: feed.muted ? Style.muted : null
    symbol: feed.muted ? "󰍭" : "󰍬"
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
                visible: face.width >= root.activityIndicatorWidth && !root.panelOpen && root.feed.levelAvailable
                anchors.right: parent.right
                width: 26; height: parent.height
                feed: root.feed
                ink: root.feed.muted ? root.tones.muted : root.tint
                motionEnabled: root.tones.motionEnabled
            }
            Text {
                visible: face.width >= root.activityIndicatorWidth && (root.panelOpen || !root.feed.levelAvailable)
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                font.family: root.tones.family
                font.pixelSize: 13
                font.bold: true
                color: root.tint
                text: root.panelOpen ? "Mic" : "N/A"
            }
        }
    }
    activityShortcut: ActivityShortcut {
        opensPanel: !root.single
        // A different input can take over while the same mute action is held.
        actionId: root.single ? (root.single.properties["object.serial"] ?? root.single.id) + ":" + text : label
        text: opensPanel ? "" : root.feed.muted ? "Unmute" : "Mute"
        textSample: opensPanel ? "" : "Unmute"
        label: opensPanel ? "Manage microphones" : text + " microphone"
        icon: opensPanel ? "󰅀" : ""
        fallback: opensPanel ? "⌄" : ""
        tinted: true
        onActivated: root.feed.toggle(root.single)
    }
    panel: Component { MicrophonePanel { capture: root } }
    compactPanel: panel
}

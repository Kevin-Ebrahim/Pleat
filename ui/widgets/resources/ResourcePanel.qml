pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Column {
    id: root
    required property var source
    readonly property var tones: source.tones
    readonly property bool settings: source.settingsOpen
    property var islandPage: null
    property int tab: 0
    spacing: 13

    function handleEscape() {
        if (!settings) return false
        source.settingsOpen = false
        return true
    }
    Component.onDestruction: if (source) source.settingsOpen = false
    readonly property Component panelHeader: Component {
        Item {
            PanelTitle {
                tones: root.tones
                width: gear.visible ? gear.x : parent.width
                text: root.settings ? "Widget settings" : root.source.heading
            }
            PanelIconButton {
                id: gear
                visible: root.source.metrics.length > 1 || root.source.spec.interactions.right === "action"
                anchors.right: parent.right
                anchors.rightMargin: -10
                tones: root.tones
                label: "Widget settings"
                icon: "󰒓"; fallback: "⚙"
                onActivated: root.source.settingsOpen = !root.settings
            }
        }
    }

    Column {
        visible: root.settings
        width: parent.width
        spacing: 10
        Repeater {
            model: root.source.metrics.length > 1 ? root.source.metrics : []
            delegate: Item {
                id: placement
                required property string modelData
                width: root.width; height: choices.height
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    font.family: root.tones.family
                    font.pixelSize: 13
                    color: root.tones.ink
                    text: placement.modelData.toUpperCase()
                }
                SegmentedControl {
                    id: choices
                    x: 36; width: parent.width - x
                    tones: root.tones
                    accented: true
                    Accessible.name: placement.modelData.toUpperCase() + " placement"
                    labels: ["Group", "Solo", "Hide"]
                    selectedIndex: root.source.modes[placement.modelData] ?? 0
                    onChosen: index => root.source.place(placement.modelData, index)
                }
            }
        }
        Text {
            visible: root.source.metrics.length > 1
            width: parent.width
            font.family: root.tones.family
            font.pixelSize: 12
            color: root.tones.muted
            wrapMode: Text.Wrap
            text: root.source.metrics.filter(k => root.source.modes[k] !== 2).length === 1 ? "Keep one resource visible." : "Group two or more to share a widget."
        }
        RadioToggle {
            visible: root.source.spec.interactions.right === "action"
            tones: root.tones
            label: "Right-click to open " + root.source.monitorName
            checked: root.source.shortcut
            busy: false
            onToggled: {
                root.source.shortcut = !root.source.shortcut
                root.source.save()
            }
        }
    }

    SegmentedControl {
        width: parent.width
        visible: !root.settings
        tones: root.tones
        labels: ["Details", "History", "Apps"]
        selectedIndex: root.tab
        accented: true
        onChosen: index => root.tab = index
    }
    Row {
        id: dials
        width: parent.width
        spacing: 4
        visible: !root.settings && root.tab !== 1 && root.source.combined
        ListHover { id: dialHover }
        Repeater {
            id: metrics
            model: root.source.combined ? root.source.members : []
            delegate: SegmentButton {
                id: option
                required property string modelData
                group: metrics
                current: root.source.metric === modelData
                tones: root.tones
                label: modelData.toUpperCase() + " " + value.text
                labelOpacity: 0
                hitMargin: dials.spacing / 2
                hoverEnabled: dialHover.hoverEnabled
                onActiveFocusChanged: if (activeFocus) dialHover.keyboardNavigation = true
                width: (dials.width + dials.spacing) / root.source.members.length - dials.spacing
                height: 90
                radius: 13
                backgroundColor: current ? Qt.alpha(root.tones.accent, 0.2) : "transparent"
                onActivated: root.source.selected = modelData
                ResourceDial {
                    motionEnabled: root.tones.motionEnabled
                    anchors.centerIn: value
                    width: Math.max(0, Math.min(implicitWidth, Math.floor(option.width) - dials.spacing))
                    height: width
                    accent: root.source.colors[option.modelData]
                    track: root.tones.line
                    percent: ResourceFeed.sample[option.modelData]?.percent ?? null
                }
                Text {
                    id: value
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 30
                    font.family: root.tones.family
                    font.pixelSize: 15
                    font.bold: true
                    color: root.tones.ink
                    text: root.source.percentage(option.modelData)
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 64
                    font.family: root.tones.family
                    font.pixelSize: 12
                    font.bold: option.current
                    color: root.tones.ink
                    text: option.modelData.toUpperCase()
                }
            }
        }
    }
    Loader {
        width: parent.width
        active: !root.settings && root.tab !== 2
        visible: active
        sourceComponent: root.tab === 0 ? details : history
    }
    Component { id: details; ResourceDetails { source: root.source } }
    Component { id: history; ResourceHistory { source: root.source } }
    ResourceApps {
        width: parent.width
        source: root.source
        visible: !root.settings && root.tab === 2
    }

    PanelButton {
        width: parent.width; height: 34
        tones: root.tones
        secondary: true
        enabled: root.settings || root.source.canLaunch
        label: root.settings ? "Done" : enabled ? "Open " + root.source.monitorName + " ↗" : "btop or terminal unavailable"
        onActivated: {
            if (root.settings) root.source.settingsOpen = false
            else {
                root.source.launch()
                root.islandPage?.host.dismiss()
            }
        }
    }
}

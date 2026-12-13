pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire

Item {
    id: root
    required property bool output
    property bool choosing: false
    readonly property var node: output ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
    readonly property var audio: node?.audio ?? null
    readonly property bool muted: audio?.muted ?? false
    readonly property int level: Math.round((audio?.volume ?? 0) * 100)
    readonly property var devices: Pipewire.nodes.values.filter(n =>
        !n.isStream && n.isSink === output && n.audio)
    readonly property string icon: {
        if (!output) return muted || !audio ? "󰍭" : "󰍬"
        if (!audio || muted || !level) return ""
        if (/head(phone|set)|earbuds/i.test(title(node))) return "󰋋"
        return level >= 67 ? "" : level >= 34 ? "" : ""
    }
    implicitHeight: 80 + choices.height

    PwObjectTracker { objects: root.node ? [root.node] : [] }

    function title(device) {
        return device?.description || device?.nickname || device?.name || "Unavailable"
    }

    function setVolume(value) {
        if (!audio) return
        audio.volume = Math.max(0, Math.min(1, value))
        if (audio.muted && value > 0) audio.muted = false
    }

    function scrollVolume(deltaY) {
        if (deltaY !== 0) setVolume(level / 100 + deltaY / 2400)
    }

    function toggleMute() {
        if (audio) audio.muted = !audio.muted
    }

    Text {
        text: root.output ? "Output" : "Input"
        font.family: Style.family
        font.pixelSize: 12
        color: Style.muted
    }

    Rectangle {
        x: -6; y: 17
        width: 30; height: 30; radius: 15
        color: mute.containsMouse ? Style.line : "transparent"
        Glyph {
            anchors.centerIn: parent
            icon: root.icon
            fallback: root.muted ? "×" : root.output ? "Vol" : "Mic"
            tint: root.muted ? Style.accent : Style.ink
        }
        MouseArea {
            id: mute
            anchors.fill: parent
            enabled: !!root.audio
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: root.toggleMute()
            Accessible.role: Accessible.Button
            Accessible.name: (root.muted ? "Unmute " : "Mute ") + (root.output ? "output" : "input")
            Accessible.onPressAction: root.toggleMute()
        }
    }

    Item {
        x: 31; y: 17; height: 30
        width: parent.width - 85
        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - 18)
            font.family: Style.family
            font.pixelSize: 14
            textFormat: Text.PlainText
            text: root.title(root.node)
            elide: Text.ElideRight
            color: select.containsMouse ? Style.accent : Style.ink
        }
        Glyph {
            anchors.verticalCenter: parent.verticalCenter
            x: label.width + 3
            visible: select.enabled
            icon: "󰅀"
            fallback: "v"
            size: 15
            rotation: root.choosing ? 180 : 0
            tint: Style.muted
        }
        MouseArea {
            id: select
            anchors.fill: parent
            enabled: root.devices.length > 1 || (!root.node && root.devices.length > 0)
            onEnabledChanged: if (!enabled) root.choosing = false
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.choosing = !root.choosing
        }
    }
    Text {
        anchors.right: parent.right
        y: 17; height: 30
        verticalAlignment: Text.AlignVCenter
        font.family: Style.family
        font.pixelSize: 14
        font.bold: true
        color: Style.accent
        text: !root.audio ? "—" : root.muted ? "Muted" : root.level + "%"
    }

    Flickable {
        id: choices
        y: 48
        width: parent.width
        height: Math.min(150, contentHeight)
        contentHeight: list.height
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        Column {
            id: list
            Repeater {
                model: root.choosing ? root.devices : []
                delegate: Rectangle {
                    id: option
                    required property var modelData
                    width: choices.width
                    height: 30
                    radius: 7
                    color: pointer.containsMouse ? Style.line : "transparent"
                    Text {
                        x: 7; width: parent.width - 14
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: Style.family
                        font.pixelSize: 13
                        color: option.modelData === root.node ? Style.accent : Style.ink
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: root.title(option.modelData)
                    }
                    MouseArea {
                        id: pointer
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.output) Pipewire.preferredDefaultAudioSink = option.modelData
                            else Pipewire.preferredDefaultAudioSource = option.modelData
                            root.choosing = false
                        }
                    }
                }
            }
        }
    }

    Item {
        anchors.bottom: parent.bottom
        width: parent.width; height: 30
        opacity: !root.audio || root.muted ? 0.45 : 1
        Repeater {
            model: 40
            delegate: Rectangle {
                required property int index
                x: Math.round(index * (parent.width - width) / 39)
                anchors.verticalCenter: parent.verticalCenter
                width: 4; height: 7 + index * 0.35
                radius: 2
                color: index < Math.round(root.level * 0.4) ? Style.accent : Style.line
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: !!root.audio
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => root.setVolume(mouse.x / width)
            onPositionChanged: mouse => { if (pressed) root.setVolume(mouse.x / width) }
            onWheel: wheel => root.scrollVolume(wheel.angleDelta.y)
        }
    }
}

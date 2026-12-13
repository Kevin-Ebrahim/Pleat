pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire

Item {
    id: root
    required property AudioDevice channel
    property bool choosing: false
    implicitHeight: 80 + choices.height

    Text {
        text: root.channel.output ? "Output" : "Input"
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
            icon: root.channel.icon
            fallback: root.channel.muted ? "×" : root.channel.output ? "Vol" : "Mic"
            tint: root.channel.muted ? Style.accent : Style.ink
        }
        MouseArea {
            id: mute
            anchors.fill: parent
            enabled: !!root.channel.audio
            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: root.channel.toggleMute()
            Accessible.role: Accessible.Button
            Accessible.name: (root.channel.muted ? "Unmute " : "Mute ") + (root.channel.output ? "output" : "input")
            Accessible.onPressAction: root.channel.toggleMute()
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
            text: root.channel.title(root.channel.node)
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
            enabled: root.channel.devices.length > 1 || (!root.channel.node && root.channel.devices.length > 0)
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
        text: !root.channel.audio ? "—" : root.channel.muted ? "Muted" : root.channel.level + "%"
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
                model: root.choosing ? root.channel.devices : []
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
                        color: option.modelData === root.channel.node ? Style.accent : Style.ink
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: root.channel.title(option.modelData)
                    }
                    MouseArea {
                        id: pointer
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (root.channel.output) Pipewire.preferredDefaultAudioSink = option.modelData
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
        opacity: !root.channel.audio || root.channel.muted ? 0.45 : 1
        Repeater {
            model: 40
            delegate: Rectangle {
                required property int index
                x: Math.round(index * (parent.width - width) / 39)
                anchors.verticalCenter: parent.verticalCenter
                width: 4; height: 7 + index * 0.35
                radius: 2
                color: index < Math.round(root.channel.level * 0.4) ? Style.accent : Style.line
            }
        }
        MouseArea {
            anchors.fill: parent
            enabled: !!root.channel.audio
            cursorShape: Qt.PointingHandCursor
            onPressed: mouse => root.channel.setVolume(mouse.x / width)
            onPositionChanged: mouse => { if (pressed) root.channel.setVolume(mouse.x / width) }
            onWheel: wheel => {
                if (wheel.angleDelta.y !== 0)
                    root.channel.setVolume(root.channel.level / 100 + wheel.angleDelta.y / 2400)
            }
        }
    }
}

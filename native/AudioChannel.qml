pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire

Item {
    id: root
    property WidgetState widget: null
    property var tones: widget?.tones ?? Style
    required property AudioDevice channel
    property bool choosing: false
    implicitHeight: 80 + choices.height

    Text {
        text: root.channel.output ? "Output" : "Input"
        font.family: root.tones.family
        font.pixelSize: 12
        color: root.tones.muted
    }

    Rectangle {
        x: -6; y: 17
        width: 30; height: 30; radius: 15
        color: mute.containsMouse ? root.tones.line : "transparent"
        Glyph {
            anchors.centerIn: parent
            family: root.tones.family
            icon: root.channel.icon
            fallback: root.channel.muted ? "×" : root.channel.output ? "Vol" : "Mic"
            tint: root.channel.muted ? root.tones.accent : root.tones.ink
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
            font.family: root.tones.family
            font.pixelSize: 14
            textFormat: Text.PlainText
            text: root.channel.title(root.channel.node)
            elide: Text.ElideRight
            color: select.containsMouse ? root.tones.accent : root.tones.ink
        }
        Glyph {
            anchors.verticalCenter: parent.verticalCenter
            x: label.width + 3
            visible: select.enabled
            family: root.tones.family
            icon: "󰅀"
            fallback: "v"
            size: 15
            rotation: root.choosing ? 180 : 0
            tint: root.tones.muted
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
        font.family: root.tones.family
        font.pixelSize: 14
        font.bold: true
        color: root.tones.accent
        text: !root.channel.audio ? "—" : root.channel.muted ? "Muted" : root.channel.level + "%"
    }

    Flickable {
        id: choices
        PanelScroll on contentY { id: motion; widget: root.widget }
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
                    color: pointer.containsMouse && !motion.scrolling ? root.tones.line : "transparent"
                    Text {
                        x: 7; width: parent.width - 14
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: root.tones.family
                        font.pixelSize: 13
                        color: option.modelData === root.channel.node ? root.tones.accent : root.tones.ink
                        elide: Text.ElideRight
                        textFormat: Text.PlainText
                        text: root.channel.title(option.modelData)
                    }
                    MouseArea {
                        id: pointer
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPressed: motion.stop()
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
                color: index < Math.round(root.channel.level * 0.4) ? root.tones.accent : root.tones.line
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

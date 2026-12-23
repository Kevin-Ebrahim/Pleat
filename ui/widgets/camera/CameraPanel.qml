pragma ComponentBehavior: Bound
import QtQuick
import "../.."

CapturePanel {
    id: root
    readonly property string activityCaption: capture.title
    Rectangle {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 48; height: 48; radius: 16
        color: Qt.alpha(root.tones.accent, 0.14)
        Glyph {
            anchors.centerIn: parent
            choices: root.capture.iconChoices
            fallback: root.capture.fallback
            family: root.tones.family
            size: 28
            tint: root.tones.accent
        }
    }
    Text {
        visible: !root.capture.active
        anchors.horizontalCenter: parent.horizontalCenter
        font.family: root.tones.family
        font.pixelSize: 13
        color: root.tones.muted
        text: "No camera in use"
    }
    Repeater {
        model: root.capture.feed.inputs
        CaptureDevice {
            id: device
            width: root.width
            tones: root.tones
            fallback: root.capture.title
            detail: "In use by " + root.capture.feed.clients(device.modelData)
        }
    }
}

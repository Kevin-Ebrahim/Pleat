pragma ComponentBehavior: Bound
import QtQuick
import ".."

Column {
    id: root
    required property var capture
    property PopupPage islandPage
    readonly property var tones: capture.tones
    readonly property Component islandHeader: islandPage?.islandHeader?.paired ? null : close
    spacing: 12

    Component {
        id: close
        Item {
            PopupCloseButton {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                title: root.capture.title
                tones: root.tones
                onDismissed: immediate => root.islandPage.host.dismiss(immediate)
            }
        }
    }

    Connections {
        target: root.capture
        function onActiveChanged() {
            if (!root.capture.active && root.islandPage?.presented) root.islandPage.host.dismiss()
        }
    }
}

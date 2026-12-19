pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import ".."

// Allocate an overlay only for the row being inspected.
Loader {
    id: root
    required property var tones
    required property string label
    required property bool requested
    property bool useWindowBounds: false
    property Item topBoundary: null
    active: visible && requested && !!label
    sourceComponent: ToolTip {
        id: tip
        parent: root.parent
        visible: true
        delay: Date.now() - Style.lastHintClosed < 250 ? 0 : 450
        Component.onDestruction: if (visible) Style.lastHintClosed = Date.now()
        enter: null
        exit: null
        padding: 9
        readonly property Item page: {
            if (root.useWindowBounds) return parent.Window.contentItem ?? parent
            for (let node = parent; node; node = node.parent)
                if (node instanceof PopupPage) return node
            return parent.Window.contentItem ?? parent
        }
        readonly property point origin: parent.mapToItem(page, 0, 0)
        width: Math.min(320, page.width, caption.implicitWidth + padding * 2)
        x: Math.max(-origin.x, Math.min(page.width - origin.x - width, (parent.width - width) / 2))
        readonly property real roomAbove: root.topBoundary
            ? parent.mapToItem(root.topBoundary, 0, 0).y : origin.y
        y: roomAbove >= height + 5 ? -height - 5 : Math.max(parent.height, -roomAbove) + 5
        background: Rectangle {
            color: Qt.tint(root.tones.paper, Qt.alpha(root.tones.ink, 0.10))
            border.color: root.tones.line
            radius: 9
        }
        contentItem: Text {
            id: caption
            text: root.label
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            Binding on maximumLineCount { when: !!root.topBoundary; value: 8 }
            elide: root.topBoundary ? Text.ElideRight : Text.ElideNone
            color: root.tones.ink
            font.family: root.tones.family
            font.pixelSize: 12
        }
    }
}

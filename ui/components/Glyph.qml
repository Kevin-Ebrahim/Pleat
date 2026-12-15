import QtQuick
import Quickshell
import ".."

Item {
    id: root
    property string icon: ""
    property var choices: [icon]
    property string fallback: "?"
    property int size: 18
    property string family: Style.family
    property color tint: Style.ink
    implicitWidth: size
    implicitHeight: size

    // A damaged image can pass lookup and fail to decode. Skip it until
    // the choices change, including when a watched file is replaced.
    property var rejected: []
    onChoicesChanged: if (rejected.length) rejected = []
    // Test font coverage at one size. Probing the missing character at each
    // new display size can stall the first frame that uses it.
    FontMetrics {
        id: probe
        font.family: root.family
        font.pixelSize: 18
    }
    TextMetrics {
        id: missing
        font: probe.font
        text: "\u{10fffd}"
    }
    readonly property string selected: {
        for (const choice of choices) {
            if (!choice || rejected.includes(choice)) continue
            if (choice.startsWith("file:")) return choice
            if (choice.startsWith("app:")) {
                if (Quickshell.hasThemeIcon(choice.slice(4))) return choice
                continue
            }
            // At small sizes letters like R can match the missing glyph's bounds.
            if (/^[ -~]+$/.test(choice) || probe.tightBoundingRect(choice) !== missing.tightBoundingRect) return choice
        }
        return ""
    }
    readonly property bool image: selected.startsWith("app:") || selected.startsWith("file:")

    Image {
        anchors.fill: parent
        sourceSize: Qt.size(root.size, root.size)
        fillMode: Image.PreserveAspectFit
        source: root.selected.startsWith("app:") ? Quickshell.iconPath(root.selected.slice(4), true)
              : root.image ? root.selected : ""
        onStatusChanged: {
            if (status !== Image.Error) return
            const broken = root.selected
            Qt.callLater(() => {
                if (root.selected === broken && status === Image.Error)
                    root.rejected = [...root.rejected, broken]
            })
        }
    }

    // Nerd Font symbols often extend outside the cell. Centre the ink on both axes.
    FontMetrics {
        id: metrics
        font.family: root.family
        font.pixelSize: root.size
    }
    TextMetrics {
        id: ink
        font: metrics.font
        text: root.image ? "" : root.selected
    }
    readonly property rect bounds: ink.tightBoundingRect
    Text {
        anchors.centerIn: parent
        visible: !root.selected
        text: root.fallback
        textFormat: Text.PlainText
        font.family: root.family
        font.pixelSize: 12
        scale: Math.min(1, root.width / Math.max(1, implicitWidth))
        color: root.tint
    }
    Text {
        visible: !root.image && !!root.selected
        text: ink.text
        textFormat: Text.PlainText
        font: metrics.font
        color: root.tint
        scale: Math.min(1, root.width / Math.max(1, root.bounds.width))
        x: (root.width - root.bounds.width) / 2 - root.bounds.x
        y: (root.height - root.bounds.height) / 2 - root.bounds.y - baselineOffset
    }
}

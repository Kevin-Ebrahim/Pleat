import QtQuick

Item {
    id: root
    required property string icon
    property string fallback: "?"
    property int size: 18
    property color tint: Style.ink
    implicitWidth: size
    implicitHeight: size

    // Nerd Font symbols often extend outside the cell. Centre the ink on both axes.
    FontMetrics {
        id: metrics
        font.family: "monospace"
        font.pixelSize: root.size
    }
    readonly property rect bounds: metrics.tightBoundingRect(icon)
    readonly property bool missing: bounds === metrics.tightBoundingRect("\u{10fffd}")
    Text {
        anchors.centerIn: parent
        visible: root.missing
        text: root.fallback
        font.family: Style.family
        font.pixelSize: 12
        color: root.tint
    }
    Text {
        visible: !root.missing
        text: root.icon
        font: metrics.font
        color: root.tint
        x: (root.width - root.bounds.width) / 2 - root.bounds.x
        y: (root.height - root.bounds.height) / 2 - root.bounds.y - baselineOffset
    }
}

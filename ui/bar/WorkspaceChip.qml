pragma ComponentBehavior: Bound
import QtQuick
import ".."
import "Workspace.js" as Workspace

Item {
    id: chip
    required property var strip
    required property int number
    required property bool leaving
    readonly property int modelData: number
    readonly property var workspace: strip.local[number]
    readonly property var windows: workspace?.toplevels.values ?? []
    readonly property bool occupied: windows.length > 0
    readonly property var activeWindow: windows.find(window => window.activated) ?? null
    property var lastUsed: null
    onActiveWindowChanged: if (activeWindow) lastUsed = activeWindow
    onWindowsChanged: if (!windows.includes(lastUsed)) lastUsed = activeWindow
    readonly property bool urgent: workspace?.urgent ?? false
    readonly property bool current: number === strip.current
    readonly property string label: Workspace.label(number, strip.indicator, strip.skin.labels)
    readonly property bool image: label.startsWith("app:")
    readonly property real extent: strip.compact ? (strip.indicator === "pills" || strip.indicator === "aurora" ? 24 : 20)
        : image ? height : Math.max(height, Math.min(112, Math.ceil(Math.max(normal.advanceWidth, bold.advanceWidth)) + 8))
    readonly property real corner: Math.min(height / 2, strip.skin.radius ?? height / 2)
    readonly property real center: parent.x + x + presence * extent / 2
    readonly property bool covered: strip.filled && !!strip.selected && Math.abs(center - strip.selectionCenter) < extent / 2
    readonly property color ink: covered ? Style.paper : current && !strip.filled ? strip.accent
        : strip.skin.color ?? Style.ink
    property real presence: leaving ? 0 : 1
    signal collapsed()
    width: Math.round((extent + strip.gap) * presence)
    height: Math.max(26, (strip.skin.font_size ?? 14) + 6)
    enabled: !leaving
    opacity: presence
    onPresenceChanged: if (!presence && leaving) collapsed()
    Behavior on presence {
        enabled: !Style.reduced
        NumberAnimation {
            duration: chip.leaving ? Style.dismissMs : 165
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }

    TextMetrics { id: normal; text: chip.label; font: chip.strip.labelFont(Font.Normal) }
    TextMetrics { id: bold; text: chip.label; font: chip.strip.labelFont(Font.Bold) }
    readonly property real pressScale: face.scale
    property real hover: pointer.containsMouse ? 1 : 0
    HoverFade on hover {}
    PressFace {
        id: face
        down: pointer.pressed && pointer.containsMouse
        width: chip.extent; height: chip.height
        x: (chip.presence - 1) * width / 2
        Rectangle {
            anchors.fill: parent
            radius: chip.corner
            color: Style.line
            opacity: chip.current || chip.covered ? 0 : chip.hover
        }
        Item {
            anchors.fill: parent
            opacity: chip.current || chip.covered || chip.occupied || chip.urgent
                || chip.strip.skin.show_occupancy === false ? 1 : 0.48 + 0.52 * chip.hover
            Rectangle {
                anchors.centerIn: parent
                visible: chip.strip.compact
                opacity: !chip.strip.selected ? 1
                    : Math.min(1, Math.max(0, (Math.abs(chip.center - chip.strip.selectionCenter) - 8) / 7))
                height: chip.strip.indicator === "bars" || chip.strip.indicator === "aurora" ? 4 : 6
                width: chip.strip.indicator === "bars" ? 10 : height
                radius: height / 2
                color: chip.ink
            }
            Text {
                visible: !chip.strip.compact && !chip.image
                anchors.centerIn: parent
                width: parent.width - 4
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                textFormat: Text.PlainText
                font: chip.current ? bold.font : normal.font
                text: chip.label
                color: chip.ink
            }
            Glyph {
                visible: chip.image && !chip.strip.compact
                anchors.centerIn: parent
                icon: visible ? chip.label : ""
                fallback: String(chip.number)
                tint: chip.ink
                size: Math.min(20, chip.height - 8)
            }
        }
        Rectangle {
            visible: chip.urgent
            anchors.right: parent.right
            anchors.top: parent.top
            width: 8; height: 8; radius: 4
            color: chip.strip.warm
            border.color: Style.paper
            border.width: 1
        }
    }
    MouseArea {
        id: pointer
        // Meet the neighbouring target halfway across the gap without moving the face.
        x: chip.x > 0 ? -chip.strip.gap / 2 : 0
        width: chip.extent - x + (chip.number === chip.strip.ids[chip.strip.ids.length - 1] ? 0 : chip.strip.gap / 2)
        anchors.verticalCenter: parent.verticalCenter
        height: chip.strip.height
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        Accessible.name: "Workspace " + chip.number
        Accessible.role: Accessible.Button
        Accessible.description: (chip.urgent ? "Urgent, " : "") + chip.windows.length + " windows"
        Accessible.onPressAction: chip.strip.activate(chip.number)
        onClicked: chip.strip.activate(chip.number)
        onEntered: chip.strip.hoveredChip = chip
        onExited: if (chip.strip.hoveredChip === chip) chip.strip.hoveredChip = null
    }
}

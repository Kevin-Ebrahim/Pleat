pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import ".."

Surface {
    id: root
    required property var group
    required property Item bar
    required property real shoulder
    property real extension: 0
    property real rightExtension: extension
    property real drop: 0
    property real passiveDrop: 0
    readonly property bool notch: group.shape === "notch"
    readonly property bool transparent: color.a === 0 && bottomColor.a === 0
    property real origin: group.x ?? 0
    x: origin - extension
    y: notch ? 0 : Style.top
    width: (group.width ?? 0) + extension + rightExtension
    height: Style.top + Style.diameter - y + drop + passiveDrop
    baseRadius: drop + passiveDrop > 0 ? Math.min(Style.popupRadius, height / 2) : height / 2
    skin: group.style ?? ({})
    topLeftRadius: notch ? 0 : radius
    topRightRadius: topLeftRadius

    // A Region uses window coordinates even when the row has scaled to fit.
    readonly property Region region: Region {
        x: root.bar.x + root.x * root.bar.scale
        y: root.y * root.bar.scale
        width: root.transparent ? 0 : root.width * root.bar.scale
        height: (root.height - root.passiveDrop) * root.bar.scale
        radius: root.radius * root.bar.scale
        topLeftRadius: root.topLeftRadius * root.bar.scale
        topRightRadius: topLeftRadius
    }

    // A solid, borderless notch curves back into the screen edge.
    Repeater {
        model: root.notch && !root.border.width && root.bottomColor === root.color ? 2 : 0
        delegate: Shape {
            id: corner
            required property int index
            width: Math.min(root.radius, root.shoulder)
            height: width
            x: index ? root.width : -width
            transform: Scale { xScale: corner.index ? -1 : 1; origin.x: corner.width / 2 }
            ShapePath {
                strokeWidth: -1
                fillColor: root.color
                startX: 0; startY: 0
                PathCubic {
                    control1X: corner.width * 0.55; control1Y: 0
                    control2X: corner.width; control2Y: corner.height * 0.45
                    x: corner.width; y: corner.height
                }
                PathLine { x: corner.width; y: 0 }
                PathLine { x: 0; y: 0 }
            }
        }
    }
}

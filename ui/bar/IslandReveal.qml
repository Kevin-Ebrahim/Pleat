import QtQuick
import ".."

Item {
    id: root
    required property bool showing
    property bool animate: true
    property bool waitForExpansion: true
    // Without travel, keep the space until the last visible frame.
    readonly property bool expanded: showing || (Style.reduced && fade > 0)
    readonly property real progress: resize.value
    IslandResize {
        id: resize
        destination: root.expanded ? 1 : 0
        motionEnabled: root.animate
    }

    // Wait for space on entry. On exit the content fades from its current
    // opacity while the surface is still near its full size.
    readonly property real fade: animate ? opacityProgress : Number(showing)
    property real opacityProgress: showing && (Style.reduced || !waitForExpansion || progress >= 0.5) ? 1 : 0
    Behavior on opacityProgress {
        enabled: root.animate
        NumberAnimation { duration: Style.islandFadeMs }
    }
}

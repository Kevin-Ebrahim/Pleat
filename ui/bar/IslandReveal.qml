import QtQuick
import ".."

Item {
    id: root
    required property bool showing
    property bool animate: true
    property bool waitForExpansion: true
    // Without travel, keep the space until the last visible frame.
    readonly property bool expanded: showing || (Style.reduced && fade > 0)
    property real progress: expanded ? 1 : 0
    IslandResize on progress {
        enabled: root.animate && !Style.reduced
    }

    // Wait for space on entry. On exit the content fades from its current
    // opacity while the surface is still near its full size.
    property real fade: showing && (Style.reduced || !waitForExpansion || progress >= 0.5) ? 1 : 0
    Behavior on fade {
        enabled: root.animate
        NumberAnimation { duration: Style.islandFadeMs }
    }
}

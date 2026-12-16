import QtQuick
import ".."

Item {
    id: root
    required property bool showing
    property bool animate: true
    property real progress: showing ? 1 : 0
    IslandResize on progress {
        enabled: root.animate && !Style.reduced
    }

    // Wait for space on entry. On exit the content fades from its current
    // opacity while the surface is still near its full size.
    property real fade: showing && progress >= 0.5 ? 1 : 0
    Behavior on fade {
        enabled: root.animate && !Style.reduced
        NumberAnimation { duration: Style.islandFadeMs }
    }
}

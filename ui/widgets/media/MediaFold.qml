pragma ComponentBehavior: Bound
import QtQuick
import "../.."

// The waveform starts in either activity slot. Work in clock coordinates
// so the destination stays beside the title as the player changes width.
Item {
    id: root
    required property IslandPlayer player
    required property var paper
    required property real fold
    required property real iconSize
    required property real originX
    required property real bodyY

    // Drop clear of the digits before crossing to the title.
    readonly property real drop: 1 - Math.pow(1 - fold, 3)
    readonly property real travel: Math.max(0, Math.min(1, (fold - 0.25) / 0.30))
    readonly property real slide: travel * travel * (3 - 2 * travel)
    readonly property real size: player?.artworkSize ?? 0
    readonly property real tileSize: iconSize + (size - iconSize) * fold
    readonly property real start: originX - tileSize / 2
    readonly property real target: (width - (player?.width ?? 0)) / 2
        + (player?.foldInset ?? 0) + size - tileSize

    Item {
        width: root.player?.artworkSlot ?? 0
        height: width
        x: root.start + (root.target - root.start) * root.slide - tile.x
        y: root.height * root.drop
        clip: root.fold > 0
        MediaTile {
            id: tile
            media: root.player?.media ?? null
            paper: root.paper
            x: (root.player?.artworkGap ?? 0) / 2
            y: (root.height - root.iconSize) / 2 * (1 - root.drop) + root.bodyY * root.drop
            // Render the image and its rounded mask once at the open size.
            width: root.size
            transformOrigin: Item.TopLeft
            scale: width ? root.tileSize / width : 1
        }
    }
}

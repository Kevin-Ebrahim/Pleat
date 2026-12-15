pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property var dynamic
    required property ActivitySlot leftSlot
    required property ActivitySlot rightSlot
    required property PopupHost host
    readonly property bool panelActive: host.trigger === root
    signal popupRequested(StatusWidget target, bool immediate)
    required property StatusWidget timeWidget
    readonly property Text label: timeWidget?.clockLabel ?? null
    readonly property real restingWidth: timeWidget?.width ?? 0

    readonly property int artSize: Math.round(height * 0.61)
    readonly property real needed: Math.max(40, (label?.width ?? 0) / 2 + 48 - restingWidth / 2)
    readonly property real reveal: panelActive ? host.reveal : 0
    readonly property real padding: dynamic?.surface.style.padding ?? 9
    readonly property real openExtension: ((host.switchingPages ? host.fullWidth : host.targetWidth) - restingWidth) / 2 - padding
    readonly property alias feedback: meter
    readonly property real leftExtension: extension(leftEnd)
    readonly property real rightExtension: extension(rightEnd)

    function extension(end) {
        const compact = end.extent + (meter.extension - end.extent) * meter.progress
        return Math.min(end.room, Math.max(0, compact + (openExtension - compact) * reveal))
    }
    width: restingWidth + leftExtension + rightExtension
    height: Style.diameter

    ActivityEnd {
        id: leftEnd
        clock: root
        slot: root.leftSlot
        room: root.dynamic?.leftRoom ?? 0
    }
    ActivityEnd {
        id: rightEnd
        clock: root
        slot: root.rightSlot
        room: root.dynamic?.rightRoom ?? 0
    }

    // Give the artwork's place to the player name, whichever side it came from.
    Item {
        id: heading
        readonly property ActivityEnd side: rightEnd.coverFold > 0 ? rightEnd : leftEnd
        readonly property real progress: side.current ? side.coverFold : root.reveal
        readonly property WidgetState widget: side.coverFold > 0 ? side.media : root.host.widget
        readonly property bool titleFits: caption.implicitWidth <= caption.width
        width: playerIcon.width + (titleFits ? 7 + caption.implicitWidth : 0)
        x: side.leading ? 16 - root.padding : root.width + root.padding - 16 - width
        height: parent.height
        opacity: Math.max(0, (progress - 0.65) / 0.35 - meter.progress * 2)
        // When the title won't fit, one activity icon is enough.
        visible: opacity > 0 && (titleFits || widget !== rightEnd.provider || side === rightEnd)
        MouseArea {
            enabled: root.panelActive && root.host.opened && parent.opacity === 1
            width: heading.width + 12
            height: parent.height
            x: -6
            cursorShape: Qt.PointingHandCursor
            Accessible.role: Accessible.Button
            Accessible.name: "Close " + caption.text
            Accessible.onPressAction: root.host.dismiss(true)
            onClicked: root.host.dismiss()
        }
        Glyph {
            id: playerIcon
            anchors.verticalCenter: parent.verticalCenter
            choices: heading.widget?.spec.source === "clock" ? ["󰃭"] : heading.widget?.iconChoices ?? []
            fallback: heading.widget?.spec.source === "clock" ? "D" : heading.widget?.fallback ?? ""
            size: 16
            tint: root.host.tones.accent
        }
        Text {
            id: caption
            x: playerIcon.width + 7
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, (root.host.targetWidth - (root.label?.width ?? 0)) / 2 - 50)
            text: (heading.widget as MediaState)?.playerName ?? (heading.widget?.spec.source === "clock" ? "Calendar" : heading.widget?.title ?? "")
            visible: heading.titleFits
            opacity: Math.max(0, Math.min(1, (heading.side.space + root.padding
                + (root.restingWidth - (root.label?.width ?? 0)) / 2 - implicitWidth - 40) / 10))
            textFormat: Text.PlainText
            font.family: root.label?.font.family ?? Style.family
            font.pixelSize: 12
            color: root.host.tones.accent
        }
    }
    IslandFeedback {
        id: meter
        x: -root.padding
        width: progress > 0.5 ? root.width + 2 * root.padding : 0
        height: root.height
        dynamic: root.dynamic
        extension: Math.max(root.needed, (Math.max(240, (root.label?.width ?? 0) + 176) - root.restingWidth) / 2 - root.padding)
        clockWidth: (root.label?.width ?? 0)
        family: root.label?.font.family ?? Style.family
        ink: root.label?.color ?? Style.ink
    }
}

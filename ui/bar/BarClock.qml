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
    signal popupRequested(StatusWidget target)
    required property StatusWidget timeWidget
    readonly property Text label: timeWidget?.clockLabel ?? null
    readonly property real restingWidth: timeWidget?.width ?? 0

    // Keep the outgoing icons until the last fold finishes. Hit targets follow
    // the live selection so a closing icon cannot open a different activity.
    readonly property var selection: [leftSlot.current, rightSlot.current]
    property var presented: []
    onSelectionChanged: if (!fold || selection.some(Boolean)) presented = selection
    onFoldChanged: if (!fold) presented = selection

    // The resting clock can still reopen a paused player.
    readonly property var players: [...leftSlot.members, ...rightSlot.members]
        .filter(item => item?.provider instanceof MediaState)
    readonly property StatusWidget playerWidget: {
        if (panelActive && players.includes(host.owner)) return host.owner
        return presented.find(item => players.includes(item))
            ?? players.find(item => item.provider.available
                && !(leftSlot.members.includes(item) ? leftSlot.current : rightSlot.current)) ?? null
    }
    readonly property MediaState media: playerWidget?.provider as MediaState
    readonly property bool mediaRight: rightSlot.members.includes(playerWidget)
    readonly property bool showingMedia: !!media && presented.includes(playerWidget)
    readonly property int artSize: Math.round(height * 0.61)
    readonly property real room: dynamic?.room ?? 0
    readonly property real inset: (restingWidth - (root.label?.width ?? 0)) / 2
    readonly property real needed: artSize + Math.max(6, 20 - inset)
    readonly property bool expanded: room >= needed && (leftSlot.active.length > 0 || rightSlot.active.length > 0
        || (panelActive && host.opened))
    readonly property real reveal: panelActive ? host.reveal : 0
    readonly property real padding: dynamic?.surface.style.padding ?? 9
    readonly property real openExtension: (host.targetWidth - restingWidth) / 2 - padding
    readonly property alias feedback: meter
    readonly property real compact: Math.round(needed * fold * (1 - meter.progress) + meter.extension * meter.progress)
    // A resize can take space away faster than the close animation.
    readonly property real extension: Math.min(room, compact * (1 - reveal) + openExtension * reveal)
    property real fold: expanded ? 1 : 0
    Behavior on fold {
        enabled: !Style.reduced
        NumberAnimation {
            duration: 320
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
        }
    }
    width: restingWidth + 2 * extension
    height: Style.diameter

    Loader {
        anchors.fill: parent
        active: root.showingMedia && (root.expanded || root.fold > 0 || root.reveal > 0)
        // Fade the two ends before either reaches the time.
        opacity: Math.max(0, Math.min(1, (root.fold + root.reveal) * 2, (root.inset + root.extension - root.artSize - 10) / 10))
        visible: opacity > 0 && root.room >= root.needed
        sourceComponent: Item {
            id: ends
            readonly property bool paused: !root.media?.active
            // Keep one cover throughout the fold. Follow the page when the
            // player chooser scrolls, clipping at the bottom of the header.
            Item {
                x: -root.padding
                opacity: Math.max(1 - meter.progress * 2, Math.min(1, root.reveal * 2))
                y: root.height * root.reveal
                width: parent.width + 2 * root.padding
                height: 72
                clip: root.reveal > 0
                MediaTile {
                    media: root.media
                    paper: root.dynamic?.surface.style.background ?? Style.paper
                    x: (root.mediaRight ? parent.width - root.padding - 10 - root.artSize : root.padding + 10)
                       * (1 - root.reveal) + 21 * root.reveal
                    y: (root.height - root.artSize) / 2 * (1 - root.reveal)
                       + (8 - (root.playerWidget?.page.scrollOffset ?? 0)) * root.reveal
                    width: root.artSize + (58 - root.artSize) * root.reveal
                }
            }
            Row {
                visible: !root.presented[root.mediaRight ? 0 : 1]
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: root.mediaRight ? parent.left : parent.right
                anchors.horizontalCenterOffset: (root.mediaRight ? 1 : -1) * (10 + root.artSize / 2)
                opacity: Math.max(0, 1 - root.reveal * 3 - meter.progress * 2)
                spacing: 2
                height: root.artSize
                Repeater {
                    model: ends.paused ? [12, 12] : [6, 14, 10, 16, 7]
                    Rectangle {
                        required property int modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: ends.paused ? 4 : 2
                        height: modelData
                        radius: 1
                        color: root.playerWidget?.spec.active_color ?? Style.accent
                    }
                }
            }
        }
    }

    MouseArea {
        id: pointer
        property StatusWidget pressedPlayer: null
        anchors.fill: parent
        anchors.leftMargin: -root.padding
        anchors.rightMargin: -root.padding
        anchors.topMargin: root.dynamic?.surface.shape === "notch" ? -Style.top : 0
        enabled: !!root.dynamic && root.players.length > 0
        hoverEnabled: enabled
        cursorShape: root.playerWidget ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: pressedPlayer = root.playerWidget
        onClicked: if (pressedPlayer === root.playerWidget) root.popupRequested(root.playerWidget)
        Accessible.role: Accessible.Button
        Accessible.name: (root.label?.text ?? "") + " " + (root.playerWidget?.provider?.title ?? "")
        Accessible.onPressAction: root.popupRequested(root.playerWidget)
    }

    // Activities without a custom compact view use their widget icon and panel.
    component ActivityButton: MouseArea {
        id: button
        required property ActivitySlot slot
        readonly property StatusWidget target: root.presented[slot === root.leftSlot ? 0 : 1] ?? null
        readonly property WidgetState provider: target?.provider ?? null
        property StatusWidget pressedTarget: null
        width: root.extension + root.padding + Math.min(8, root.inset)
        height: root.height
        x: slot === root.leftSlot ? -root.padding : root.width + root.padding - width
        opacity: Math.max(0, root.fold - root.reveal * 3 - meter.progress * 2)
        visible: !!provider && target !== root.playerWidget && opacity > 0 && root.room >= root.needed
        enabled: visible && slot.current === target && root.reveal === 0 && meter.progress === 0
        cursorShape: Qt.PointingHandCursor
        onPressed: pressedTarget = target
        onClicked: if (pressedTarget === target) root.popupRequested(target)
        Accessible.role: Accessible.Button
        Accessible.name: provider?.title ?? ""
        Accessible.onPressAction: root.popupRequested(target)
        Loader {
            anchors.centerIn: parent
            active: button.visible
            sourceComponent: Glyph {
                choices: button.provider?.iconChoices ?? []
                fallback: button.provider?.fallback ?? ""
                family: button.provider?.spec.font ?? Style.family
                size: 16
                tint: button.provider?.tint ?? Style.accent
            }
        }
    }
    ActivityButton { slot: root.leftSlot }
    ActivityButton { slot: root.rightSlot }

    // Keep the icon fixed so eliding the name never schedules a row layout during the fold.
    Item {
        x: 16 - root.padding
        height: parent.height
        opacity: Math.max(0, (root.reveal - 0.65) / 0.35 - meter.progress * 2)
        visible: opacity > 0
        Glyph {
            id: playerIcon
            anchors.verticalCenter: parent.verticalCenter
            choices: root.media?.iconChoices ?? []
            fallback: root.media?.fallback ?? "♪"
            size: 16
            tint: root.media?.tones.accent ?? Style.accent
        }
        Text {
            x: playerIcon.width + 7
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, (root.width - (root.label?.width ?? 0)) / 2 + root.padding - 50)
            text: root.media?.playerName ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: root.label?.font.family ?? Style.family
            font.pixelSize: 12
            color: root.media?.tones.accent ?? Style.accent
        }
    }
    IslandFeedback {
        id: meter
        x: -root.padding
        width: root.width + 2 * root.padding
        height: root.height
        dynamic: root.dynamic
        extension: Math.max(root.needed, (Math.max(240, (root.label?.width ?? 0) + 176) - root.restingWidth) / 2 - root.padding)
        reveal: root.reveal
        clockWidth: (root.label?.width ?? 0)
        family: root.label?.font.family ?? Style.family
        ink: root.label?.color ?? Style.ink
    }
    PopupCloseButton {
        x: root.width + root.padding - width - 3
        y: (root.height - height) / 2
        opacity: Math.max(0, (root.reveal - 0.65) / 0.35)
        visible: opacity > 0
        enabled: root.host.opened
        tones: root.media?.tones ?? Style
        title: root.media?.title ?? ""
        onDismissed: immediate => root.host.dismiss(immediate)
    }
}

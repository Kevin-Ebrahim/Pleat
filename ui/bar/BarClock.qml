pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property var dynamic
    required property ActivityModel model
    required property PopupHost host
    property PopupHost activeHost: host
    readonly property bool panelActive: host.trigger === root
    readonly property Item keyboardTarget: leftEnd.keyTarget.enabled ? leftEnd.keyTarget
        : rightEnd.keyTarget.enabled ? rightEnd.keyTarget : leftBadge.visible ? leftBadge : null
    // Releasing layer-shell keyboard input leaves Qt focus on the last control.
    function clearActivityFocus() {
        leftBadge.focus = false
        rightBadge.focus = false
        lowerBadge.focus = false
        leftEnd.keyTarget.focus = false
        rightEnd.keyTarget.focus = false
    }
    signal popupRequested(StatusWidget target, bool immediate)
    signal overflowRequested(bool immediate)
    signal stackRequested(bool leading, bool immediate)
    readonly property bool stackOpen: host.owner instanceof ActivityStack
    required property StatusWidget timeWidget
    readonly property Text label: timeWidget?.clockLabel ?? null
    readonly property real restingWidth: timeWidget?.width ?? 0

    readonly property real reveal: panelActive ? host.reveal * (host.moving ? host.motion.reveal : 1) : 0
    readonly property real padding: dynamic?.surface.padding ?? 0
    readonly property real targetExtension: (host.targetWidth - restingWidth) / 2 - padding
    readonly property real openExtension: host.switchingPages
        ? (host.fullWidth - restingWidth) / 2 - padding : targetExtension
    // During page switches the meter must fit both the current and destination widths.
    readonly property real meterRoom: panelActive && host.joined && host.opened
        ? Math.min(panelRoom, openExtension, targetExtension) : room
    readonly property alias feedback: meter
    readonly property bool usingShortcut: !!rightEnd.shortcut && rightEnd.interacting
    readonly property real room: dynamic?.room ?? 0
    readonly property real panelRoom: Style.reduced ? room : dynamic?.panelRoom ?? 0
    readonly property real outer: Math.max(8, 14 - padding)
    // Both the readings and the badges start from the text, independent of island padding.
    readonly property real labelMargin: (restingWidth - (label?.width ?? 0)) / 2
    readonly property real badgeEdge: labelMargin - Style.activityInset
    readonly property real overlap: Math.min(4, Math.floor(badgeEdge) - 2)
    // The resting island already includes the badge padding. Reserve only the
    // extra room needed for a 40 px end and its shortcut when the panel opens.
    readonly property real needed: Math.max(40 - padding, outer + Style.activityShortcutSize - overlap)
    // The switcher sizes itself around the resting ends, so it cannot constrain them.
    readonly property real available: Math.max(0, (panelActive && !stackOpen && host.joined
        ? Math.min(panelRoom, openExtension) : room) - outer + overlap)
    // Keep only the visual of the last activity. Selection and hit targets
    // follow the live model, including a restart during the fade.
    function animateActivities() {
        return ((model.primary ?? displayed)?.provider?.tones.motionEnabled ?? meter.completion.animate)
            && (model.secondary?.provider?.tones.motionEnabled ?? true)
    }
    readonly property bool empty: !model.primary && !model.secondary
    property real presence: empty ? 0 : 1
    Behavior on presence {
        // With travel, the width guard already reveals fresh entries.
        enabled: (Style.reduced || root.presence > 0) && !root.panelActive
        onTargetValueChanged: fade.duration = root.animateActivities() ? Style.islandFadeMs : 0
        NumberAnimation { id: fade }
    }
    property StatusWidget displayed
    Binding on displayed {
        when: !root.empty || (!root.presence && (!root.compact || meter.completion.showing))
        value: root.model.primary
        restoreMode: Binding.RestoreNone
    }

    readonly property real contentWidth: Math.max(leftEnd.preferred, rightEnd.preferred)
    readonly property real target: contentWidth > 0 && contentWidth <= available ? outer + contentWidth - overlap : 0
    // Keep the outgoing panel's artwork until the fold finishes, but aim
    // straight for the idle clock if its activity has already stopped.
    readonly property bool keepEnds: empty ? Style.reduced && presence > 0 : host.opened || model.active.length > 0
    readonly property real closedTarget: Math.max(keepEnds ? target : 0, meter.completion.extension)
    // Keep the clock fixed. A shortcut needs only its own width on the right.
    readonly property bool resizeEnds: animateActivities() && !(stackOpen && host.instant)
    readonly property real compact: leftResize.value
    readonly property real rightCompact: rightResize.value
    IslandResize { id: leftResize; motionEnabled: root.resizeEnds; destination: root.closedTarget }
    IslandResize {
        id: rightResize
        motionEnabled: root.resizeEnds
        destination: root.keepEnds && root.target && !rightEnd.current ? meter.completion.extension
            : root.keepEnds && root.target && rightEnd.shortcut
            ? Math.max(rightEnd.outer + rightEnd.preferred - rightEnd.overlap, meter.completion.extension) : root.closedTarget
    }

    readonly property real closedExtension: compact + (meter.displayExtension - compact) * meter.progress
    readonly property real closedRightExtension: rightCompact + (meter.displayExtension - rightCompact) * meter.progress
    // Widen the clock before the panel unfolds below it.
    readonly property real span: 1 - Math.pow(1 - reveal, 3)
    function extensionFor(closed) {
        // A reading or meter can outlive the panel that made space for it.
        const resting = Math.min(room, closed)
        return Math.min(panelRoom, Math.max(0, resting + (openExtension - resting) * span))
    }
    readonly property real extension: extensionFor(closedExtension)
    readonly property real rightExtension: extensionFor(closedRightExtension)
    width: restingWidth + extension + rightExtension
    height: Style.diameter

    ActivityEnd {
        id: leftEnd
        clock: root
        leading: true
        current: root.displayed
    }
    ActivityEnd {
        id: rightEnd
        clock: root
        leading: false
        current: root.model.secondary ?? (shortcut ? root.displayed : null)
        shortcut: root.empty ? leftEnd.provider?.activityShortcut ?? null : root.model.shortcut
    }

    // Preserve the selected pair. Any live readings without a visible end
    // share the two margins of the clock, with capture indicators first.
    readonly property var badges: model.active
        .filter(item => !target || meter.showing || !model.selected.includes(item))
        .sort((a, b) => b.provider.indicatorPriority - a.provider.indicatorPriority)
    // Split the left margin when three captures need badges. The right
    // margin keeps its existing overflow menu for everything else.
    readonly property bool splitBadges: !!badges[2]?.provider?.indicatorPriority
    readonly property var trailingBadges: badges.filter((_, i) => i > 0 && !(splitBadges && i === 2))
    // Centre a lone badge and the digits together within the fixed clock surface.
    readonly property real readingOffset: !target && !meter.showing && badges.length === 1
        ? (Style.activityBadgeSize + Style.pillLabelGap) / 2 : 0
    readonly property alias leadingBadge: leftBadge
    readonly property alias trailingBadge: rightBadge
    readonly property alias splitBadge: lowerBadge
    ActivityBadge {
        id: leftBadge
        clock: root
        leading: true
    }
    ActivityBadge {
        id: lowerBadge
        clock: root
        leading: true
        lower: true
    }
    ActivityBadge {
        id: rightBadge
        clock: root
        leading: false
    }

    function headerOpacity(progress) {
        return host.opacity * Math.max(0, (progress - 0.65) / 0.35 - meter.progress * 2)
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
        opacity: root.headerOpacity(progress)
        // When the title won't fit, one activity icon is enough.
        visible: !panelHeader.replacesHeading && !root.stackOpen && opacity > 0 && (titleFits || widget !== rightEnd.provider || side === rightEnd || !!rightEnd.shortcut)
        MouseArea {
            id: closeHeading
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
        PressFace {
            anchors.fill: parent
            down: closeHeading.pressed && closeHeading.containsMouse
            motionEnabled: root.host.tones.motionEnabled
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
                opacity: Math.max(0, Math.min(1, (root.extension + root.padding
                    + (root.restingWidth - (root.label?.width ?? 0)) / 2 - implicitWidth - 40) / 10))
                textFormat: Text.PlainText
                font.family: root.label?.font.family ?? Style.family
                font.pixelSize: 12
                color: root.host.tones.accent
            }
        }
    }
    readonly property alias header: panelHeader
    IslandHeader {
        id: panelHeader
        clock: root
        opacity: replacesHeading ? heading.opacity : root.headerOpacity(root.reveal * (page?.opacity ?? 0))
    }
    Binding {
        target: root.label
        property: "opacity"
        when: !!root.label
        value: Math.max(0, 1 - 2 * meter.swap)
    }
    Binding {
        target: root.label
        property: "anchors.verticalCenterOffset"
        when: !!root.label && !Style.reduced
        value: -5 * meter.swap
    }
    IslandFeedback {
        id: meter
        clock: root
        extension: Math.max(status ? 0 : root.needed, (preferredWidth - root.restingWidth) / 2 - root.padding)
        clockWidth: (root.label?.width ?? 0)
        family: root.label?.font.family ?? Style.family
        ink: root.label?.color ?? Style.ink
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: end
    required property var clock
    required property bool leading
    required property StatusWidget current
    property ActivityShortcut shortcut: null
    readonly property WidgetState provider: current?.provider ?? null
    readonly property MediaState media: shortcut ? null : provider as MediaState
    readonly property bool playerOpen: !!media && clock.host.owner === current && clock.panelActive
    // A page exchange can reverse while the cover is between the two positions.
    readonly property real coverFold: media && clock.panelActive && clock.host.switchingPages && !Style.reduced
        ? clock.reveal * current.page.blend : playerOpen ? clock.reveal : 0
    readonly property alias keyTarget: hit
    readonly property bool interacting: hit.enabled && (hit.containsMouse || hit.pressed || hit.activeFocus)
    readonly property int iconSize: shortcut ? 24 : provider?.activityIndicator ? 18 : 12
    readonly property int textGap: 6
    readonly property int textWidth: Math.min(88, Math.ceil(measure.advanceWidth))
    readonly property int full: measure.text ? textWidth + (shortcut ? 16 : iconSize + textGap) : iconSize
    // Fit an hour digit in a narrow fold before falling back to the icon.
    readonly property bool fitTime: !shortcut && !!current?.counter
        && clock.available >= iconSize + textGap + Math.ceil(textWidth * 10 / 13)
    readonly property real preferred: !current ? 0 : full <= clock.available ? full
        : fitTime ? Math.floor(clock.available) : iconSize
    readonly property bool expanded: preferred > iconSize && !!measure.text
    // A surviving wave can use the space as it opens. A new reading needs
    // its full width before it can be shown without clipping either end.
    readonly property real room: Math.max(0, clock.extension + clock.overlap - clock.outer)
    readonly property bool stretch: !!media && !!clock.model.secondary
    readonly property real contentWidth: stretch ? Math.max(preferred, Math.min(room, clock.contentWidth)) : preferred
    readonly property real slotWidth: stretch ? contentWidth : clock.contentWidth
    readonly property real inset: (slotWidth - contentWidth) / 2
    // Keep the shortcut under the pointer when a timer crosses an hour.
    property real shortcutInset: 0
    Binding on shortcutInset {
        when: !end.shortcut || !end.interacting
        value: end.inset
        restoreMode: Binding.RestoreNone
    }
    readonly property real contentX: (leading ? clock.outer : 0) + (shortcut ? Math.min(inset, shortcutInset) : inset)
    readonly property real fade: Math.max(0, Math.min(clock.presence, (room - (shortcut ? preferred : slotWidth) + 12) / 12,
        1 - clock.feedback.progress * 2, shortcut ? 1 - clock.reveal * 3 : 1))
    x: leading ? clock.extension - width + clock.overlap : clock.extension + clock.restingWidth - clock.overlap
    width: clock.outer + slotWidth
    height: clock.height
    visible: !!provider && !!clock.target && (fade > 0 || coverFold > 0)

    // A reset can clear the reading and change the shortcut before selection
    // settles. Keep the last painted state while input follows the live model.
    property var face: ({})
    Binding on face {
        when: !end.clock.empty
        delayed: true
        value: end.shortcut ? {
            text: end.shortcut.text,
            icon: end.shortcut.icon,
            fallback: end.shortcut.fallback,
            active: end.provider?.active ?? false,
            disabled: !end.shortcut.enabled
        } : {text: end.provider?.activityText ?? ""}
        restoreMode: Binding.RestoreNone
    }
    TextMetrics {
        id: measure
        font.family: end.provider?.spec.font ?? Style.family
        font.pixelSize: end.shortcut ? 12 : 13
        font.bold: true
        text: {
            const label = String(end.face.text ?? "")
            if (!end.shortcut && /^\d{1,3}%$/.test(label)) return "888%"
            return label.replace(/[0-9]/g, "8")
        }
    }

    MouseArea {
        id: hit
        anchors.fill: parent
        readonly property ActivityShortcut action: end.provider?.activityShortcut ?? null
        readonly property string description: end.shortcut?.label ?? [end.provider?.title, end.provider?.activityText].filter(Boolean).join(" ")
        property StatusWidget pressedTarget: null
        property ActivityShortcut pressedShortcut: null
        property string pressedAction: ""
        // Keep the original click target while the waveform becomes the cover.
        enabled: !end.clock.empty && end.visible && end.fade > 0.9 && (!end.coverFold || end.playerOpen)
            && (!end.shortcut || end.shortcut.enabled)
        readonly property bool stacked: !end.shortcut && end.clock.model.choices(end.current).length > 1
        acceptedButtons: Qt.LeftButton | (!end.shortcut && action?.enabled ? Qt.MiddleButton : 0)
            | (stacked ? Qt.RightButton : 0)
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        activeFocusOnTab: !end.coverFold
        Accessible.role: Accessible.Button
        Accessible.name: end.playerOpen ? "Close " + description : description
        Accessible.description: stacked ? "Right-click or press Down to switch activities" : ""
        function activate(byPointer, quick = false) {
            if (!enabled) return
            if ((!end.shortcut && !quick) || action?.opensPanel) end.clock.popupRequested(end.current, !byPointer)
            else if (action?.enabled) action.activated(byPointer)
        }
        onPressed: {
            pressedTarget = end.current
            pressedShortcut = end.shortcut
            pressedAction = action?.label ?? ""
        }
        onClicked: mouse => {
            if (pressedTarget !== end.current || pressedShortcut !== end.shortcut) return
            if (mouse.button === Qt.RightButton) {
                end.clock.stackRequested(end.leading, false)
                return
            }
            const quick = mouse.button === Qt.MiddleButton
            if ((quick || end.shortcut) && pressedAction !== action?.label) return
            activate(true, quick)
        }
        Keys.onReturnPressed: activate(false)
        Keys.onEnterPressed: activate(false)
        Keys.onSpacePressed: activate(false, !!action?.enabled)
        Keys.onDownPressed: event => {
            event.accepted = stacked
            if (stacked) end.clock.stackRequested(end.leading, true)
        }
        Accessible.onPressAction: activate(false)
    }

    FocusRing {
        tones: end.provider?.tones ?? Style
        visible: hit.enabled && hit.activeFocus
        anchors.fill: end.shortcut ? indicator : hit
        anchors.margins: end.shortcut ? -3 : 0
        radius: height / 2
    }

    PressFace {
        id: indicator
        down: hit.pressed && hit.containsMouse
        motionEnabled: end.provider?.tones.motionEnabled ?? true
        anchors.verticalCenter: parent.verticalCenter
        x: end.contentX
        width: end.contentWidth
        height: end.iconSize
        baseOpacity: end.fade * Math.max(0, 1 - end.coverFold * 3) * (end.face.disabled ? 0.45 : 1)
        visible: opacity > 0
        Loader {
            anchors.fill: parent
            active: !!end.provider
            sourceComponent: end.shortcut ? actionButton : end.media ? end.media.activityIndicator : reading
        }
    }

    Component {
        id: actionButton
        Rectangle {
            radius: height / 2
            color: Qt.alpha(end.provider?.tones.accent ?? Style.accent, hit.containsMouse ? 0.22 : 0.12)
            HoverFade on color { enabled: indicator.motionEnabled && !hit.activeFocus }
            SwapGlyph {
                anchors.centerIn: parent
                buttonIcon: true
                visible: !end.expanded
                alternate: end.face.active ?? false
                animate: (end.provider as MediaState)?.animatePlayback ?? false
                choices: [end.face.icon ?? ""]
                fallback: end.face.fallback ?? ""
                size: 15
                family: measure.font.family
                tint: end.provider?.tones.accent ?? Style.accent
            }
            Text {
                anchors.centerIn: parent
                visible: end.expanded
                width: end.textWidth
                elide: Text.ElideRight
                text: end.face.text ?? ""
                textFormat: Text.PlainText
                font: measure.font
                color: end.provider?.tones.accent ?? Style.accent
            }
        }
    }

    Component {
        id: reading
        Row {
            spacing: end.textGap
            Loader {
                visible: !!sourceComponent
                enabled: false
                clip: true
                width: end.iconSize
                height: width
                sourceComponent: end.media ? null : end.provider?.activityIndicator ?? null
            }
            Glyph {
                visible: !end.provider?.activityIndicator
                anchors.verticalCenter: parent.verticalCenter
                choices: end.provider?.iconChoices ?? []
                fallback: end.provider?.fallback ?? ""
                width: end.iconSize
                size: 16
                family: measure.font.family
                tint: hit.containsMouse ? Style.ink : end.provider?.tint ?? Style.accent
                HoverFade on tint { enabled: indicator.motionEnabled && !hit.activeFocus }
            }
            Text {
                visible: end.expanded
                anchors.verticalCenter: parent.verticalCenter
                text: end.face.text ?? ""
                textFormat: Text.PlainText
                font: measure.font
                width: Math.max(0, end.preferred - end.iconSize - end.textGap)
                height: 18
                verticalAlignment: Text.AlignVCenter
                fontSizeMode: end.fitTime ? Text.HorizontalFit : Text.FixedSize
                minimumPixelSize: 10
                elide: Text.ElideRight
                color: end.provider?.data.running ? Style.ink : Style.muted
            }
        }
    }

    // Reveal the artwork from the waveform only as the player unfolds.
    Loader {
        id: cover
        active: end.playerOpen || end.coverFold > 0
        // Drop clear of the digits first. Finish crossing before the page
        // becomes visible, keeping the tile's right edge beside the title.
        readonly property real drop: 1 - Math.pow(1 - end.coverFold, 3)
        readonly property real travel: Math.max(0, Math.min(1, (end.coverFold - 0.25) / 0.30))
        readonly property real slide: travel * travel * (3 - 2 * travel)
        readonly property real tileSize: end.iconSize + (58 - end.iconSize) * end.coverFold
        readonly property real start: end.contentX + (end.contentWidth - tileSize) / 2
        readonly property real target: (end.clock.width - (end.current?.page.width ?? 0)) / 2
            + (end.current?.page.foldInset ?? 0) + 58 - tileSize - end.x
        x: start + (target - start) * slide - 7
        y: end.height * drop
        width: 72; height: 72
        clip: end.coverFold > 0
        opacity: Math.min(1, end.coverFold * 3, end.current?.page.opacity ?? 1)
        sourceComponent: Item {
            MediaTile {
                media: end.media
                paper: end.clock.dynamic?.surface.style.background ?? Style.paper
                x: 7
                y: (end.height - end.iconSize) / 2 * (1 - cover.drop)
                    + (8 - (end.current?.page.scrollOffset ?? 0)) * cover.drop
                // Render the image and its rounded mask once at the open size.
                width: 58
                transformOrigin: Item.TopLeft
                scale: cover.tileSize / width
            }
        }
    }
}

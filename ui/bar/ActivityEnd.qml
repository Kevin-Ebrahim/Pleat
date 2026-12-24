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
        ? clock.reveal * current.islandPage.blend : playerOpen ? clock.reveal : 0
    readonly property alias keyTarget: hit
    readonly property bool interacting: hit.enabled && (hit.containsMouse || hit.pressed || hit.activeFocus)
    readonly property int symbolSize: 12
    readonly property int iconSize: shortcut ? Style.activityShortcutSize : provider?.activityIndicator ? 18 : symbolSize
    // The pause/play hover circle includes space on both sides of the symbol.
    readonly property real shortcutInset: shortcut instanceof PauseShortcut ? (iconSize - symbolSize) / 2 : 0
    readonly property real outer: clock.outer - shortcutInset
    readonly property real overlap: clock.overlap + (clock.trailingBadges.length ? 0 : shortcutInset)
    readonly property int iconWidth: !shortcut && provider?.activityIndicator && provider.activityIndicatorWidth <= clock.available
        ? provider.activityIndicatorWidth : iconSize
    readonly property int textGap: 6
    readonly property int textWidth: Math.min(88, Math.ceil(measure.advanceWidth))
    readonly property int full: measure.text ? textWidth + (shortcut ? 16 : iconWidth + textGap) : iconWidth
    // Fit an hour digit in a narrow fold before falling back to the icon.
    function fitsTime(pixels) {
        return clock.available >= iconWidth + textGap + Math.ceil(pixels * 10 / 13)
    }
    readonly property bool fitTime: !shortcut && !!current?.counter && fitsTime(textWidth)
    readonly property real preferred: !current ? 0
        : full <= clock.available || (shortcut && !shortcut.icon && !shortcut.fallback) ? full
        : fitTime ? Math.floor(clock.available) : iconWidth
    readonly property bool expanded: preferred > iconWidth && !!measure.text
    // A surviving wave can use the space as it opens. A new reading needs
    // its full width before it can be shown without clipping either end.
    readonly property real room: Math.max(0, (leading ? clock.extension : clock.rightExtension) + overlap - outer)
    readonly property bool stretch: !!media && !!clock.model.secondary
    readonly property real contentWidth: stretch ? Math.max(preferred, Math.min(room, clock.contentWidth)) : preferred
    readonly property real slotWidth: stretch || shortcut ? contentWidth : clock.contentWidth
    readonly property real inset: (slotWidth - contentWidth) / 2
    readonly property real contentX: (leading ? outer : 0) + inset
    // When the whole panel fades, bring the resting controls back with it.
    function restingOpacity(progress) {
        return 1 - Math.min(1, progress * 3) * clock.host.opacity
    }
    readonly property real fade: Math.max(0, Math.min(clock.presence, (room - slotWidth + 12) / 12,
        1 - clock.feedback.progress * 2, shortcut ? restingOpacity(clock.reveal) : 1))
    x: leading ? clock.extension - width + overlap : clock.extension + clock.restingWidth - overlap
    width: outer + slotWidth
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
            sample: end.shortcut.textSample,
            icon: end.shortcut.icon,
            fallback: end.shortcut.fallback,
            active: (end.provider as MediaState)?.displayedPlaying ?? end.provider?.active ?? false,
            tinted: end.shortcut.tinted,
            disabled: !end.shortcut.enabled
        } : {
            text: end.provider?.activityText || (end.clock.host.owner === end.current
                ? end.current?.islandPage?.panel?.activityCaption ?? "" : ""),
            counter: !!end.current?.counter
        }
        restoreMode: Binding.RestoreNone
    }
    // Give all three counters the same space across rollovers and stack switches.
    readonly property string fullTime: face.counter && /^\d\d:\d\d$/.test(face.text) ? "00:" + face.text : ""
    TextMetrics {
        id: elapsed
        font: measure.font
        text: end.fullTime.replace(/[0-9]/g, "8")
    }
    readonly property string readingText: elapsed.text && fitsTime(elapsed.advanceWidth)
        ? fullTime : face.text ?? ""
    TextMetrics {
        id: measure
        font.family: end.provider?.spec.font ?? Style.family
        font.pixelSize: end.shortcut ? 12 : 13
        font.bold: true
        text: {
            const label = String(end.face.sample ?? end.readingText)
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
            pressedAction = action?.actionId ?? ""
        }
        onClicked: mouse => {
            if (pressedTarget !== end.current || pressedShortcut !== end.shortcut) return
            if (mouse.button === Qt.RightButton) {
                end.clock.stackRequested(end.leading, false)
                return
            }
            const quick = mouse.button === Qt.MiddleButton
            if ((quick || end.shortcut) && pressedAction !== action?.actionId) return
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
        baseOpacity: end.fade * end.restingOpacity(end.coverFold) * (end.face.disabled ? 0.45 : 1)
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
            color: colorFade.value
            ColorFade {
                id: colorFade
                motionEnabled: indicator.motionEnabled && !hit.activeFocus
                target: Qt.alpha(end.provider?.tones.accent ?? Style.accent,
                    end.face.tinted ? (hit.containsMouse ? 0.28 : 0.14) : hit.containsMouse ? 0.16 : 0)
            }
            SwapGlyph {
                anchors.centerIn: parent
                buttonIcon: true
                visible: !end.expanded
                alternate: end.face.active ?? false
                animate: (end.provider as MediaState)?.animatePlayback ?? false
                choices: [end.face.icon ?? ""]
                fallback: end.face.fallback ?? ""
                size: 18
                family: measure.font.family
                tint: end.provider?.tones.accent ?? Style.accent
            }
            Text {
                anchors.centerIn: parent
                visible: end.expanded
                width: end.textWidth
                horizontalAlignment: Text.AlignHCenter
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
                width: end.iconWidth
                height: end.iconSize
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
                tint: tintFade.value
                ColorFade {
                    id: tintFade
                    motionEnabled: indicator.motionEnabled && !hit.activeFocus
                    target: hit.containsMouse ? Style.ink : end.provider?.tint ?? Style.accent
                }
            }
            Text {
                visible: end.expanded
                anchors.verticalCenter: parent.verticalCenter
                // Keep the measured slot stable while the panel takes over the reading.
                readonly property string caption: end.clock.reveal > 0.5 && end.clock.host.owner === end.current
                    ? end.current?.islandPage?.panel?.activityCaption ?? "" : ""
                text: caption || end.readingText
                textFormat: Text.PlainText
                font: measure.font
                width: Math.max(0, end.preferred - end.iconWidth - end.textGap)
                height: 18
                verticalAlignment: Text.AlignVCenter
                fontSizeMode: end.fitTime ? Text.HorizontalFit : Text.FixedSize
                minimumPixelSize: 10
                elide: Text.ElideRight
                color: caption ? end.provider.tones.accent : end.provider?.data.running ? Style.ink : Style.muted
            }
        }
    }

    Loader {
        id: cover
        readonly property IslandPlayer player: end.current?.islandPage.panel as IslandPlayer
        active: !!player && (end.playerOpen || end.coverFold > 0)
        visible: !end.clock.host.moving && end.coverFold < 1 && !player?.showingQueue
        x: -end.x
        width: end.clock.width
        height: end.height
        opacity: Math.min(1, end.coverFold * 3, end.current?.islandPage.opacity ?? 1)
        sourceComponent: MediaFold {
            player: cover.player
            fold: end.coverFold
            iconSize: end.iconSize
            originX: end.x + end.contentX + end.contentWidth / 2
            bodyY: end.current?.islandPage.bodyY ?? 0
        }
    }
}

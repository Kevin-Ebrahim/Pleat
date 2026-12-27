pragma ComponentBehavior: Bound
import QtQuick
import ".."

Surface {
    id: root
    skin: currentPage?.surfaceSkin ?? options
    painted: !Style.reduced && !joined && !(moving && islandSurface)
    property var clockFill: Style.paper
    color: topFade.surfaceColor
    bottomColor: bottomFade.surfaceColor
    component SurfaceFade: ColorFade {
        required property color clockColor
        readonly property color surfaceColor: root.moving && !root.islandSurface && root.peer.joined
            ? blendFrom(clockColor, root.motion.sideBlend) : value
        motionEnabled: root.transfer < 1 && !Style.reduced
        duration: exchange.duration
        easingType: Easing.OutCubic
    }
    SurfaceFade {
        id: topFade
        target: root.topFill
        clockColor: Array.isArray(root.clockFill) ? root.clockFill[0] : root.clockFill
    }
    SurfaceFade {
        id: bottomFade
        target: root.bottomFill
        clockColor: Array.isArray(root.clockFill) ? root.clockFill[1] : root.clockFill
    }
    readonly property var tones: widget?.tones ?? Style
    required property real barScale
    readonly property real triggerSize: Style.diameter * barScale
    readonly property real triggerWidth: trigger ? Math.min(trigger.width * barScale, fullWidth) : triggerSize
    required property real edge
    required property real origin
    required property real maxHeight
    property PopupTarget owner: null
    property PopupHost peer: null
    property PopupTravel motion: null
    readonly property bool moving: !!motion?.active
    readonly property real extent: moving ? 1 : reversal.frame?.fold ?? fold
    readonly property real dockPosition: moving ? 1 : reversal.frame?.dock ?? dock
    readonly property var anchoredSpan: moving ? motion.anchoredSpan : reversal.frame?.span
    readonly property real pageBlend: !moving ? 1 : islandSurface ? motion.islandBlend : motion.sideBlend
    property bool islandSurface: false
    readonly property PopupPage currentPage: (islandSurface ? owner?.islandPage : owner?.page) ?? null
    // A second trigger can open the same widget's page from another position.
    property Item trigger: null
    property bool pinned: false
    property bool switchingPages: false
    property bool changingSurface: false
    required property real clockMinimum
    required property real clockSpace
    required property real clockWidth
    function canJoin(target) {
        // A custom popup can fold only for an activity. Its dedicated
        // compact panel, when supplied, takes priority in the fold.
        return target?.spec.popup?.qml ? !!target.spec.activity : !!target?.provider?.compactPanel
    }
    readonly property real requestedWidth: currentPage?.requestedWidth ?? Style.popupWidth
    readonly property real joinedWidth: Math.min(requestedWidth, clockSpace)
    readonly property bool joined: !!trigger && canJoin(owner)
        && joinedWidth >= Math.max(Style.popupMinWidth, clockMinimum)
    readonly property real reveal: joined ? (Style.reduced ? 1 : extent * (switchingPages ? 1 : transfer)) : 0
    property StatusWidget anchor: null
    onAnchorChanged: if (!anchor) dismiss(true)
    Connections {
        target: root.widget
        function onAvailableChanged() { if (!root.widget?.available) root.dismiss() }
    }
    property bool opened: false
    property bool instant: false
    readonly property alias viewport: content
    readonly property WidgetState widget: owner?.provider ?? null
    readonly property var options: owner?.spec.popup ?? ({})
    readonly property real speed: (options.duration ?? Style.popupOpenMs) / Style.popupOpenMs
    // Snapshot the remaining travel once, before retargeting a pointer fold.
    property real travel: 1
    property real fold: Style.reduced ? 1 : 0
    property real dock: Style.reduced ? 1 : 0
    PopupReversal {
        id: reversal
        readonly property bool allowed: (!root.islandSurface || root.joined) && !root.moving && !root.instant
            && !Style.reduced && root.speed > 0
        function redirect(opening) {
            if (!allowed) return
            if (root.joined) reverseIsland(opening, root.extent, root.speed)
            else reverse(opening, root.extent, root.dockPosition, root.speed)
        }
        onAllowedChanged: if (!allowed) clear()
        onActiveChanged: if (!active) Qt.callLater(root.settle)
    }
    readonly property real maxWidth: parent.width - 2 * edge
    readonly property real targetWidth: joined ? joinedWidth : Math.min(requestedWidth, maxWidth)
    readonly property real targetHeight: currentPage?.height ?? 0
    readonly property real surfaceWidth: currentPage?.surfaceWidth ?? targetWidth
    readonly property real targetX: Math.min(parent.width - edge - surfaceWidth,
                                            Math.max(edge, origin - surfaceWidth / 2))
    readonly property real fullWidth: interpolate(startWidth, surfaceWidth)
    readonly property real fullHeight: interpolate(startHeight, targetHeight)
    property real startWidth: 0
    property real startHeight: 0
    property real startX: 0
    property real transfer: 1

    function interpolate(from, to) {
        return Style.reduced || transfer === 1 || from === to ? to : from + (to - from) * transfer
    }

    NumberAnimation {
        id: exchange
        target: root; property: "transfer"; to: 1
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.popupSwitchEase
    }

    // Drop an island page before changing its anchor or owner. Otherwise
    // the loader briefly constructs the standalone panel as joined clears.
    function setPage(target, island, switchLayout) {
        changingSurface = switchLayout
        trigger = island
        owner = target
        changingSurface = false
    }

    // Retarget from what is on screen, including a partially completed switch.
    function select(target, island) {
        exchange.stop()
        switchingPages = joined && island === trigger && canJoin(target)
        const switchLayout = (joined || !!island) && !switchingPages
        if (owner && !instant && target.spec.popup.duration !== 0) {
            startWidth = fullWidth
            startHeight = fullHeight
            startX = restingX
            for (const child of content.children) {
                const page = child as PopupPage
                if (page.selected) {
                    page.startX = restingX
                    page.previousWidth = page.width
                }
                // The clock and side buttons have different page layouts.
                page.startBlend = switchLayout ? 0 : page.blend
            }
            transfer = 0
        } else {
            transfer = 1
        }
        setPage(target, island, switchLayout)
    }

    function showing(target, source, island, native = false) {
        return opened && owner === target && anchor === source && trigger === island
            && currentPage.customPanel === currentPage.usesCustomPanel(native)
    }

    function toggle(target, source = target, island = null, pin = false, immediate = false) {
        if (showing(target, source, island)) {
            dismiss(immediate)
            return
        }
        open(target, {anchor: source, island, pin, immediate})
    }

    // Return null for an unavailable destination, false when reusing the
    // current presentation and true when opening or switching.
    function open(target, request = {}) {
        const source = request.anchor ?? target
        if (!source?.visible || !target?.provider?.available || !target.spec.popup) return null
        const island = request.island ?? null
        const page = islandSurface ? target.islandPage : target.page
        const unchanged = showing(target, source, island, request.native)
        // The request survives reloads even when both modes currently use the same panel.
        page.nativeRequested = !!request.native
        if (unchanged) return false
        // A closing peer still owns the visible surface until the fold ends.
        const switching = !opened && (moving || (peer?.visible && (peer.opened || peer.extent > 0)))
        instant = !!request.immediate || target.spec.popup.duration === 0
        const previousOrigin = origin
        const changingPage = owner !== target || trigger !== island
        if (changingPage) select(target, island)
        pinned = !!request.pin
        anchor = source
        if (changingPage && transfer < 1) {
            exchange.duration = Style.popupSwitchMs(previousOrigin, origin)
            exchange.start()
        }
        if (!opened) travel = 1 - fold
        if (switching && !instant && !Style.reduced) motion.begin(peer, root)
        else if (!opened) reversal.redirect(true)
        opened = true
        if (moving && instant) motion.finish()
        forceActiveFocus()
        widget.refresh()
        return true
    }

    function dismiss(immediate = false, switching = false) {
        if (!opened) return
        instant = immediate || !widget?.available
        travel = fold
        reversal.redirect(false)
        opened = false
        if (moving && !switching) motion.dismiss(instant)
    }

    function settle() {
        if (opened || moving || reversal.active || (Style.reduced ? opacity > 0 : fold > 0 || dock > 0)) return
        exchange.stop()
        transfer = 1
        switchingPages = false
        pinned = false
        setPage(null, null, joined)
        anchor = null
    }

    onOpenedChanged: if (!opened) Qt.callLater(settle)
    onFoldChanged: if (!fold) Qt.callLater(settle)
    onDockChanged: if (!dock) Qt.callLater(settle)
    onOpacityChanged: if (!opacity) Qt.callLater(settle)
    onOwnerChanged: if (!owner) opened = false
    // An unavailable widget may already have lost its position in the bar.
    visible: !!widget?.available
    focus: opened
    // Focused editors and menus get first refusal. The header, body and close
    // button then share the selected panel's navigation before dismissal.
    // Accept navigation while the incoming page is still too faint to click.
    Keys.onPressed: event => {
        if (opened && !currentPage?.enabled && currentPage?.panel?.navigateWhileOpening?.(event.key))
            event.accepted = true
    }
    Keys.onEscapePressed: if (!currentPage?.panel?.handleEscape?.()) dismiss(true)

    // The moving panel includes the clock row. Keep its endpoint independent
    // of the shrinking pill so the clock can return to rest as the panel leaves.
    readonly property real headerInset: moving && joined ? triggerSize : 0
    readonly property real restingWidth: joined ? (moving ? fullWidth : clockWidth)
        : triggerWidth + (fullWidth - triggerWidth) * extent
    readonly property real restingHeight: joined ? (switchingPages ? fullHeight : targetHeight) * reveal * reveal + headerInset
        : triggerSize + (fullHeight - triggerSize) * extent
    readonly property real restingX: joined ? origin - restingWidth / 2
        : interpolate(startX, (origin - triggerWidth / 2) * (1 - extent) + targetX * extent)
    readonly property real restingY: Style.top * barScale + (joined ? triggerSize - headerInset
        : (triggerSize + 10) * dockPosition)

    x: moving ? motion.x : restingX
    y: moving ? motion.y : restingY
    width: moving ? motion.width : restingWidth
    height: moving ? motion.height : restingHeight
    radius: Math.min(height / 2, 48 * (1 - extent) + (options.radius ?? Style.popupRadius) * extent)
    clip: !Style.reduced
    opacity: Style.reduced ? (opened ? 1 : 0) : moving ? motion.opacity : 1
    Behavior on opacity {
        enabled: Style.reduced && !root.instant
        NumberAnimation { duration: (root.opened ? Style.navigationMs : Style.dismissMs) * root.speed }
    }

    readonly property real foldTiming: speed * Math.sqrt(travel)
    readonly property int openMs: Math.round((joined ? Style.islandOpenMs : Style.popupOpenMs) * foldTiming)
    readonly property int closeMs: Math.round((joined ? Style.islandCloseMs : Style.popupCloseMs) * foldTiming)
    states: [
        State {
            name: "open"
            when: root.opened && !Style.reduced
            PropertyChanges { root.fold: 1; root.dock: 1 }
        },
        // Stop an in-flight close once travel has captured its frame.
        State { name: "handoff"; when: root.moving && !root.opened }
    ]
    transitions: [
        Transition {
            to: "open"
            enabled: !root.instant && !root.moving && !reversal.active
            NumberAnimation {
                property: "fold"; duration: root.openMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.joined ? Style.islandFoldEase : Style.popupFoldEase
            }
            NumberAnimation {
                property: "dock"; duration: root.joined ? 0 : Math.round(Style.popupDockMs * root.foldTiming)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.popupDockEase
            }
        },
        Transition {
            from: "open"
            enabled: !root.instant && !root.moving && !reversal.active
            NumberAnimation {
                property: "fold"; duration: root.closeMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.joined ? Style.islandFoldEase : Style.popupFoldEase
            }
            NumberAnimation {
                property: "dock"; duration: root.joined ? 0 : root.closeMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.islandSurface ? Style.feedbackEase : Style.popupReturnEase
            }
        }
    ]

    // Keep the shared area opaque as the two static surfaces crossfade.
    Rectangle {
        visible: Style.reduced && !root.joined && root.transfer < 1
        x: Math.max(0, root.startX - root.targetX)
        width: Math.max(0, Math.min(root.startX + root.startWidth - root.targetX, root.targetWidth) - x)
        height: Math.min(root.startHeight, root.targetHeight)
        radius: root.radius
        color: root.tones.paper
    }

    Item {
        id: content
        width: root.joined ? root.targetWidth : root.interpolate(root.startWidth, root.targetWidth)
        height: root.joined ? root.targetHeight : root.fullHeight
        readonly property var initial: !root.moving ? null
            : root.islandSurface ? root.motion.start.islandFrame : root.motion.start.sideFrame
        x: initial && !root.joined ? parent.width - width + root.motion.mix(initial.x, 0)
            : (parent.width - width) / 2
        y: initial ? root.headerInset + root.motion.mix(initial.y, 0)
            : root.joined ? 0 : (parent.height - height) / 2
        opacity: root.moving ? Style.popupSwitchOpacity(root.pageBlend)
               : root.joined ? Style.popupContentOpacity(root.reveal, true)
               : root.islandSurface || Style.reduced ? Math.max(0, (root.extent - 0.38) / 0.62)
               : Style.popupContentOpacity(root.extent)
        transformOrigin: !root.moving ? Item.Center : root.joined ? Item.Top : Item.TopRight
        scale: {
            // Fit both axes during a fold. Internal page resizes keep their own layout.
            if (!initial) return root.joined ? 1 : Math.min(root.width / Math.max(1, root.fullWidth),
                                                          root.height / Math.max(1, root.fullHeight))
            const target = root.motion.destination === root ? 1 : Math.min(initial.scale, Style.popupTravelScale)
            return root.motion.mix(initial.scale, target)
        }
        visible: opacity > 0
        enabled: root.opened && opacity * root.opacity >= 0.5
    }

    PopupCloseButton {
        visible: root.painted && !root.currentPage?.headerless
        enabled: root.opened
        tones: root.tones
        title: root.widget?.title ?? ""
        fold: root.extent
        opacity: content.opacity
        onDismissed: immediate => root.dismiss(immediate)
    }
}

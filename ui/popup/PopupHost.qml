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
    readonly property real extent: moving ? 1 : fold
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
    readonly property real requestedWidth: options.width ?? Style.popupWidth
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
    readonly property int foldMs: 285
    readonly property var foldEase: [0.34, 0.1, 0.28, 1, 1, 1]
    readonly property real speed: (options.duration ?? foldMs) / foldMs
    // Snapshot the remaining travel once, before retargeting a pointer fold.
    property real travel: 1
    property real fold: Style.reduced ? 1 : 0
    property real dock: Style.reduced ? 1 : 0
    readonly property real maxWidth: parent.width - 2 * edge
    readonly property real targetWidth: joined ? joinedWidth
        : Math.min(currentPage?.trayPanel?.destinationWidth ?? requestedWidth, maxWidth)
    readonly property real targetHeight: currentPage?.height ?? 0
    // The tray page lays out at its destination while the surface clips it.
    readonly property real surfaceWidth: currentPage?.trayPanel?.surfaceWidth ?? targetWidth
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
        duration: Style.popupSwitchMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.layoutEase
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
        if (transfer < 1) exchange.start()
    }

    function toggle(target, source = target, island = null, pin = false, immediate = false) {
        if (!source?.visible || !target?.provider?.available || !target.spec.popup) return
        if (owner === target && anchor === source && trigger === island && opened) {
            dismiss(immediate)
            return
        }
        const switching = !!peer?.opened || (moving && !opened)
        instant = immediate || target.spec.popup.duration === 0
        if (owner !== target || trigger !== island) select(target, island)
        pinned = pin
        anchor = source
        if (!opened) travel = 1 - fold
        if (switching && !instant && !Style.reduced) motion.begin(peer, root)
        opened = true
        if (moving && instant) motion.finish()
        forceActiveFocus()
        widget.refresh()
    }

    function dismiss(immediate = false, switching = false) {
        if (!opened) return
        instant = immediate || (widget instanceof TrayState && !widget.available)
        travel = fold
        opened = false
        if (moving && !switching) motion.dismiss(instant)
    }

    function settle() {
        if (opened || moving || (Style.reduced ? opacity > 0 : fold > 0 || dock > 0)) return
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
    // An empty tray has already left the bar layout. Its former anchor
    // can no longer supply a position, even during an interrupted close.
    visible: !!owner && (!(widget instanceof TrayState) || widget.available)
    focus: opened
    // Focused editors and menus get first refusal. The header, body and close
    // button then share the selected panel's navigation before dismissal.
    Keys.onEscapePressed: if (!currentPage?.panel?.handleEscape?.()) dismiss(true)

    // The moving panel includes the clock row. Keep its endpoint independent
    // of the shrinking pill so the clock can return to rest as the panel leaves.
    readonly property real headerInset: moving && joined ? triggerSize : 0
    readonly property real restingWidth: joined ? (moving ? fullWidth : clockWidth)
        : triggerWidth + (fullWidth - triggerWidth) * extent
    readonly property real restingHeight: joined ? (switchingPages ? fullHeight : targetHeight) * reveal + headerInset
        : triggerSize + (fullHeight - triggerSize) * extent
    readonly property real restingX: joined ? origin - restingWidth / 2
        : interpolate(startX, (origin - triggerWidth / 2) * (1 - extent) + targetX * extent)
    readonly property real restingY: Style.top * barScale + (joined ? triggerSize - headerInset
        : (triggerSize + 10) * (moving ? 1 : dock))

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

    readonly property int openMs: Math.round(foldMs * speed * Math.sqrt(travel))
    readonly property int closeMs: currentPage?.trayPanel ? Math.round(openMs * 0.75)
        : Math.round(245 * speed * Math.sqrt(travel))
    states: State {
        name: "open"
        when: root.opened && !Style.reduced
        PropertyChanges { root.fold: 1; root.dock: 1 }
    }
    transitions: [
        Transition {
            to: "open"
            enabled: !root.instant && !root.moving
            NumberAnimation {
                property: "fold"; duration: root.openMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.widget instanceof BatteryState || root.currentPage?.headerless
                    ? Style.feedbackEase : root.foldEase
            }
            NumberAnimation {
                property: "dock"; duration: root.joined ? 0 : Math.round(215 * root.speed * Math.sqrt(root.travel))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.22, 0.75, 0.26, 1, 1, 1]
            }
        },
        Transition {
            from: "open"
            enabled: !root.instant && !root.moving
            NumberAnimation {
                property: "fold"; duration: root.closeMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.foldEase
            }
            NumberAnimation {
                property: "dock"; duration: root.joined ? 0 : root.closeMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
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
        width: root.joined || root.currentPage?.trayPanel ? root.targetWidth : root.fullWidth
        height: root.joined ? root.targetHeight : root.fullHeight
        readonly property var initial: !root.moving ? null
            : root.islandSurface ? root.motion.start.islandFrame : root.motion.start.sideFrame
        x: initial && !root.joined ? parent.width - width + root.motion.mix(initial.x, 0)
            : (parent.width - width) / 2
        y: initial ? root.headerInset + root.motion.mix(initial.y, 0)
            : root.joined ? 0 : (parent.height - height) / 2
        // The tray folds from a single icon. Hide its outer tiles until both edges clear the clip.
        readonly property real trayInset: root.currentPage?.trayPanel?.padding ?? 0
        opacity: root.moving ? root.pageBlend * root.pageBlend
               : trayInset ? Math.max(0, 1 - (root.fullWidth - root.width) / (2 * trayInset))
               : root.joined ? Math.max(0, (root.reveal - 0.62) / 0.38)
               : root.widget instanceof BatteryState ? root.extent : Math.max(0, (root.extent - 0.38) / 0.62)
        transformOrigin: {
            if (root.moving) return root.joined ? Item.Top : Item.TopRight
            if (!root.currentPage?.headerless) return Item.Center
            const anchor = root.origin - root.targetX
            return anchor < width / 4 ? Item.TopLeft : anchor > 3 * width / 4 ? Item.TopRight : Item.Top
        }
        scale: {
            if (!initial && root.currentPage?.headerless) return Style.popupScale(opacity)
            if (!initial) return root.joined ? 1 : root.width / width
            const target = root.motion.destination === root ? 1 : Math.min(initial.scale, Style.popupScale(0))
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

pragma ComponentBehavior: Bound
import QtQuick
import ".."

Surface {
    id: root
    skin: currentPage?.surfaceSkin ?? options
    painted: !Style.reduced && !joined
    color: topFade.value
    bottomColor: bottomFade.value
    component SurfaceFade: ColorFade {
        motionEnabled: root.transfer < 1 && !Style.reduced
        duration: exchange.duration
        easingType: Easing.OutCubic
    }
    SurfaceFade { id: topFade; target: root.topFill }
    SurfaceFade { id: bottomFade; target: root.bottomFill }
    readonly property var tones: widget?.tones ?? Style
    required property real barScale
    readonly property real triggerSize: Style.diameter * barScale
    readonly property real triggerWidth: trigger ? Math.min(trigger.width * barScale, fullWidth) : triggerSize
    required property real edge
    required property real origin
    required property real maxHeight
    property PopupTarget owner: null
    property bool handoff: false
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
    readonly property real reveal: joined ? (Style.reduced ? 1 : fold * (switchingPages ? 1 : transfer)) : 0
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
    readonly property real targetWidth: joined ? joinedWidth : Math.min(requestedWidth, maxWidth)
    readonly property real targetHeight: currentPage?.height ?? 0
    readonly property real targetX: Math.min(parent.width - edge - targetWidth,
                                            Math.max(edge, origin - targetWidth / 2))
    readonly property real fullWidth: interpolate(startWidth, targetWidth)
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
        duration: 200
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
            startX = x
            for (const child of content.children) {
                const page = child as PopupPage
                if (page.selected) {
                    page.startX = x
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
        instant = immediate
        if (owner !== target || trigger !== island) select(target, island)
        pinned = pin
        anchor = source
        if (!opened) travel = 1 - fold
        opened = true
        forceActiveFocus()
        widget.refresh()
    }

    function dismiss(immediate = false, switching = false) {
        if (!opened) return
        instant = immediate
        if (fold === 1) handoff = switching && !Style.reduced
        travel = fold
        opened = false
    }

    function settle() {
        if (opened || (Style.reduced ? opacity > 0 : fold > 0 || dock > 0)) return
        exchange.stop()
        transfer = 1
        switchingPages = false
        pinned = false
        handoff = false
        setPage(null, null, joined)
        anchor = null
    }

    onOpenedChanged: if (!opened) Qt.callLater(settle)
    onFoldChanged: if (!fold) Qt.callLater(settle)
    onDockChanged: if (!dock) Qt.callLater(settle)
    onOpacityChanged: if (!opacity) Qt.callLater(settle)
    onOwnerChanged: if (!owner) opened = false
    visible: !!owner
    focus: opened
    // Focused editors and menus get first refusal. The header, body and close
    // button then share the selected panel's navigation before dismissal.
    Keys.onEscapePressed: if (!currentPage?.panel?.handleEscape?.()) dismiss(true)

    x: joined ? origin - width / 2 : interpolate(startX, (origin - triggerWidth / 2) * (1 - fold) + targetX * fold)
    y: Style.top * barScale + (joined ? triggerSize : (triggerSize + 10) * dock)
    width: joined ? clockWidth : triggerWidth + (fullWidth - triggerWidth) * fold
    height: joined ? (switchingPages ? fullHeight : targetHeight) * reveal : triggerSize + (fullHeight - triggerSize) * fold
    radius: Math.min(height / 2, 48 * (1 - fold) + (options.radius ?? Style.popupRadius) * fold)
    clip: !Style.reduced
    opacity: Style.reduced && !opened ? 0 : 1
    Behavior on opacity {
        enabled: !root.instant
        NumberAnimation { duration: (root.opened ? Style.navigationMs : Style.dismissMs) * root.speed }
    }

    states: State {
        name: "open"
        when: root.opened && !Style.reduced
        PropertyChanges { root.fold: 1; root.dock: 1 }
    }
    transitions: [
        Transition {
            to: "open"
            enabled: !root.instant
            NumberAnimation {
                property: "fold"; duration: Math.round(root.foldMs * root.speed * Math.sqrt(root.travel))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.widget instanceof BatteryState ? Style.feedbackEase : root.foldEase
            }
            NumberAnimation {
                property: "dock"; duration: root.joined ? 0 : Math.round(215 * root.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.22, 0.75, 0.26, 1, 1, 1]
            }
        },
        Transition {
            from: "open"
            enabled: !root.instant
            NumberAnimation {
                property: "fold"; duration: Math.round(245 * root.speed * Math.sqrt(root.travel))
                easing.type: Easing.BezierSpline
                easing.bezierCurve: root.foldEase
            }
            NumberAnimation {
                property: "dock"; duration: root.joined ? 0 : Math.round(260 * root.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.72, 0, 0.6, 1, 1, 1]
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
        width: root.joined ? root.targetWidth : root.fullWidth
        height: root.joined ? root.targetHeight : root.fullHeight
        x: (parent.width - width) / 2
        y: root.joined ? 0 : (parent.height - height) / 2
        // During a handoff the two panels are in different places. Let their
        // contents overlap in time instead of leaving two empty backgrounds.
        opacity: root.handoff ? (root.joined ? root.reveal : root.fold)
               : root.joined ? Math.max(0, (root.reveal - 0.62) / 0.38)
               : root.widget instanceof BatteryState ? root.fold : Math.max(0, (root.fold - 0.38) / 0.62)
        transformOrigin: root.joined ? Item.Top : Item.Center
        scale: root.joined && (!root.handoff || root.fold === 1) ? 1 : root.width / width
        visible: opacity > 0
        enabled: root.opened && opacity * root.opacity >= 0.5
    }

    PopupCloseButton {
        visible: !Style.reduced && !root.joined
        enabled: root.opened
        tones: root.tones
        title: root.widget?.title ?? ""
        fold: root.fold
        opacity: content.opacity
        onDismissed: immediate => root.dismiss(immediate)
    }
}

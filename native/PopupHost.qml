pragma ComponentBehavior: Bound
import QtQuick

Surface {
    id: root
    skin: options
    painted: !Style.reduced
    duration: transfer < 1 ? exchange.duration : 0
    readonly property var tones: widget?.tones ?? Style
    required property real barScale
    readonly property real triggerSize: Style.diameter * barScale
    readonly property real triggerWidth: trigger ? Math.min(trigger.width * barScale, fullWidth) : triggerSize
    required property real edge
    required property real origin
    required property real maxHeight
    property StatusWidget owner: null
    // A second trigger can open the same widget's page from another position.
    property Item trigger: null
    property bool opened: false
    readonly property alias viewport: content
    readonly property WidgetState widget: owner?.provider ?? null
    readonly property var options: owner?.spec.popup ?? ({})
    readonly property real speed: (options.duration ?? 285) / 285
    property real fold: Style.reduced ? 1 : 0
    property real dock: Style.reduced ? 1 : 0
    readonly property real maxWidth: parent.width - 2 * edge
    readonly property real targetWidth: (owner?.page.width ?? 280) + 42
    readonly property real targetHeight: owner?.page.height ?? 0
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
        easing.bezierCurve: [0.77, 0, 0.175, 1, 1, 1]
    }

    // Retarget from what is on screen, including a partially completed switch.
    function select(target, anchor) {
        exchange.stop()
        if (owner && target.spec.popup.duration !== 0) {
            startWidth = fullWidth
            startHeight = fullHeight
            startX = x
            for (const child of content.children) {
                const page = child as PopupPage
                if (page.selected) page.startX = x
                page.startBlend = page.blend
            }
            transfer = 0
        } else {
            transfer = 1
        }
        trigger = anchor
        owner = target
        if (transfer < 1) exchange.start()
    }

    function toggle(target, anchor = null) {
        if (!target?.visible || !target.spec.popup) return
        if (owner === target && opened) {
            dismiss()
            return
        }
        if (owner !== target || trigger !== anchor) select(target, anchor)
        opened = true
        forceActiveFocus()
        widget.refresh()
    }

    function dismiss() { opened = false }

    function settle() {
        if (opened || (Style.reduced ? opacity > 0 : fold > 0 || dock > 0)) return
        exchange.stop()
        transfer = 1
        owner = null
        trigger = null
    }

    onOpenedChanged: if (!opened) Qt.callLater(settle)
    onFoldChanged: if (!fold) Qt.callLater(settle)
    onDockChanged: if (!dock) Qt.callLater(settle)
    onOpacityChanged: if (!opacity) Qt.callLater(settle)
    onOwnerChanged: if (!owner) opened = false
    visible: !!owner
    focus: opened
    Keys.onEscapePressed: dismiss()

    x: interpolate(startX, (origin - triggerWidth / 2) * (1 - fold) + targetX * fold)
    y: Style.top * barScale + (triggerSize + 10) * dock
    width: triggerWidth + (fullWidth - triggerWidth) * fold
    height: triggerSize + (fullHeight - triggerSize) * fold
    radius: Math.min(height / 2, 48 * (1 - fold) + (options.radius ?? 21) * fold)
    clip: !Style.reduced
    opacity: Style.reduced && !opened ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: 180 * root.speed } }

    states: State {
        name: "open"
        when: root.opened && !Style.reduced
        PropertyChanges { root.fold: 1; root.dock: 1 }
    }
    transitions: [
        Transition {
            to: "open"
            NumberAnimation {
                property: "fold"; duration: Math.round(285 * root.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
            }
            NumberAnimation {
                property: "dock"; duration: Math.round(215 * root.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.22, 0.75, 0.26, 1, 1, 1]
            }
        },
        Transition {
            from: "open"
            NumberAnimation {
                property: "fold"; duration: Math.round(245 * root.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
            }
            NumberAnimation {
                property: "dock"; duration: Math.round(260 * root.speed)
                easing.type: Easing.BezierSpline
                easing.bezierCurve: [0.72, 0, 0.6, 1, 1, 1]
            }
        }
    ]

    // Keep the shared area opaque as the two static surfaces crossfade.
    Rectangle {
        visible: Style.reduced && root.transfer < 1
        x: Math.max(0, root.startX - root.targetX)
        width: Math.max(0, Math.min(root.startX + root.startWidth - root.targetX, root.targetWidth) - x)
        height: Math.min(root.startHeight, root.targetHeight)
        radius: root.radius
        color: root.tones.paper
    }

    Item {
        id: content
        width: root.fullWidth
        height: root.fullHeight
        anchors.centerIn: parent
        opacity: Math.max(0, (root.fold - 0.38) / 0.62)
        scale: root.width / root.fullWidth
        visible: opacity > 0
        enabled: root.opened && opacity * root.opacity >= 0.5
    }

    PopupCloseButton {
        visible: !Style.reduced
        tones: root.tones
        title: root.widget?.title ?? ""
        fold: root.fold
        opacity: content.opacity
        onDismissed: root.toggle(root.owner)
    }
}

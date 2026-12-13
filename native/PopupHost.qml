pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root
    required property real origin
    required property real maxHeight
    property StatusWidget owner: null
    property bool opened: false
    readonly property alias viewport: content
    readonly property WidgetState widget: owner?.provider ?? null
    readonly property var options: owner?.spec.popup ?? ({})
    readonly property real speed: (options.duration ?? 285) / 285
    property real fold: Style.reduced ? 1 : 0
    property real dock: Style.reduced ? 1 : 0
    readonly property real maxWidth: parent.width - 2 * Style.edge
    readonly property real targetWidth: (owner?.page.width ?? 280) + 42
    readonly property real targetHeight: owner?.page.height ?? 0
    readonly property real targetX: Math.min(parent.width - Style.edge - targetWidth,
                                            Math.max(Style.edge, origin - targetWidth / 2))
    readonly property real fullWidth: interpolate(startWidth, targetWidth)
    readonly property real fullHeight: interpolate(startHeight, targetHeight)
    readonly property real destination: interpolate(startX, targetX)
    // Reserve the larger endpoint once, including panels taller than Audio.
    readonly property real surfaceHeight: transfer < 1 ? Math.max(startHeight, targetHeight) : targetHeight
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
    function select(target) {
        exchange.stop()
        if (owner && target.spec.popup.duration !== 0) {
            startWidth = fullWidth
            startHeight = fullHeight
            startX = destination
            for (const child of content.children) {
                const page = child as PopupPage
                page.startBlend = page.blend
            }
            transfer = 0
        } else {
            transfer = 1
        }
        owner = target
        if (transfer < 1) exchange.start()
    }

    // A single gap changes hands without reopening the island between clicks.
    property real gap: opened && !Style.reduced ? 1 : 0
    Behavior on gap {
        enabled: !Style.reduced
        NumberAnimation { duration: Math.round(205 * root.speed); easing.type: Easing.InOutCubic }
    }

    function toggle(target) {
        if (!target?.visible || !target.spec.popup) return
        if (owner === target && opened) {
            dismiss()
            return
        }
        if (owner !== target) select(target)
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
    }

    onOpenedChanged: if (!opened) Qt.callLater(settle)
    onFoldChanged: if (!fold) Qt.callLater(settle)
    onDockChanged: if (!dock) Qt.callLater(settle)
    onOpacityChanged: if (!opacity) Qt.callLater(settle)
    onOwnerChanged: if (!owner) opened = false
    visible: !!owner
    focus: opened
    Keys.onEscapePressed: dismiss()

    x: (origin - Style.diameter / 2) * (1 - fold) + destination * fold
    y: Style.top + (Style.diameter + 10) * dock
    width: Style.diameter + (fullWidth - Style.diameter) * fold
    height: Style.diameter + (fullHeight - Style.diameter) * fold
    radius: Math.min(height / 2, 48 - 27 * fold)
    color: Style.reduced ? "transparent" : Style.paper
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
        anchors.right: parent.right
        width: Math.min(root.startWidth, root.targetWidth)
        height: Math.min(root.startHeight, root.targetHeight)
        radius: root.radius
        color: Style.paper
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

    Glyph {
        anchors.centerIn: parent
        opacity: Math.max(0, 1 - root.fold * 2) * (root.owner?.spec.opacity ?? 1)
        icon: root.widget?.icon ?? ""
        size: root.owner?.spec.size ?? 18
        fallback: root.widget?.fallback ?? ""
        tint: root.widget?.tint ?? Style.ink
    }
    MouseArea {
        id: closeButton
        width: Style.diameter; height: width
        x: root.width - width - 12 * root.fold
        y: 12 * root.fold
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.toggle(root.owner)
        Accessible.role: Accessible.Button
        Accessible.name: "Close " + (root.widget?.title ?? "")
        Accessible.onPressAction: root.dismiss()
        Glyph {
            anchors.centerIn: parent
            icon: "󰅖"
            fallback: "×"
            opacity: content.opacity
            tint: closeButton.containsMouse ? Style.accent : Style.muted
        }
    }
}

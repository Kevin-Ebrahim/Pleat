pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root
    required property real origin
    property StatusWidget owner: null
    property StatusWidget pending: null
    property bool opened: false
    readonly property WidgetState widget: owner?.provider ?? null
    readonly property var options: owner?.spec.popup ?? ({})
    readonly property real speed: (options.duration ?? 285) / 285
    property real fold: Style.reduced ? 1 : 0
    property real dock: Style.reduced ? 1 : 0
    readonly property real fullWidth: Math.min(options.width ?? 322, parent.width - 2 * Style.edge)
    readonly property real fullHeight: Math.min(maxHeight, options.height ?? (body.implicitHeight + 80))
    required property real maxHeight
    readonly property real destination: Math.min(parent.width - Style.edge - fullWidth,
                                                 Math.max(Style.edge, origin - fullWidth / 2))

    function toggle(target) {
        if (!target?.visible || !target.spec.popup) return
        if (owner && owner !== target) {
            pending = pending === target ? null : target
            opened = false
            return
        }
        pending = null
        owner = target
        opened = !opened
        if (opened) widget.refresh()
    }

    function dismiss() {
        pending = null
        opened = false
    }

    function settle() {
        if (opened || (Style.reduced ? opacity > 0 : fold > 0 || dock > 0)) return
        const next = pending
        pending = null
        owner = null
        if (next) toggle(next)
    }

    // Keep the old anchor until its final frame. A second trigger can then
    // unfold from its own slot without moving the first panel sideways.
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
    color: Style.paper
    clip: true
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

    Item {
        id: content
        width: root.fullWidth - 42
        height: root.fullHeight
        anchors.centerIn: parent
        opacity: Math.max(0, (root.fold - 0.38) / 0.62)
        scale: root.width / root.fullWidth
        visible: opacity > 0
        enabled: root.opened && opacity * root.opacity >= 0.5
        Text {
            y: 14; height: 32
            width: parent.width - 36
            verticalAlignment: Text.AlignVCenter
            text: root.widget?.title ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: Style.family
            font.pixelSize: 17
            font.bold: true
            color: Style.ink
        }
        Flickable {
            y: 59
            width: parent.width
            height: parent.height - 72
            contentWidth: width
            contentHeight: body.implicitHeight + 8
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            onContentHeightChanged: returnToBounds()
            Loader {
                id: body
                width: parent.width
                sourceComponent: !root.widget ? null : root.options.qml ? custom
                    : root.widget.panel ?? standard
            }
        }
    }

    Component {
        id: standard
        ControlPanel { widget: root.widget }
    }
    Component {
        id: custom
        Item {
            implicitHeight: view.status === Loader.Error ? 40 : view.implicitHeight
            Loader {
                id: view
                width: parent.width
                property string path: root.options.qml ?? ""
                onPathChanged: if (path) setSource(path, {widget: root.widget})
            }
            Text {
                visible: view.status === Loader.Error
                text: "Unable to load panel"
                font.family: Style.family
                color: Style.muted
            }
        }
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

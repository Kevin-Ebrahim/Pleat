pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."

Item {
    id: root
    required property Workspaces strip
    required property bool available
    readonly property bool allowed: available && strip.visible && strip.skin.preview !== "none"
    property WorkspaceChip suppressed: null
    readonly property WorkspaceChip candidate: allowed && strip.hoveredChip?.occupied
        && strip.hoveredChip !== suppressed ? strip.hoveredChip : null
    property WorkspaceChip anchor: null
    property bool open: false
    readonly property var windows: anchor?.windows ?? []
    // A changing title should not repeat desktop lookups for the entire workspace.
    readonly property var applications: windows.map(window => {
        const app = window?.wayland?.appId || window?.lastIpcObject?.class || ""
        const desktop = app && DesktopEntries.applications.values.length
            ? DesktopEntries.heuristicLookup(app) : null
        return {window, app, icon: desktop?.icon, appName: desktop?.name || app || "Window"}
    })
    readonly property var entries: {
        const counts = Object.create(null)
        const items = applications.map(({window, app, icon, appName}) => {
            const title = window?.title || appName
            const ordinal = (counts[title] ?? 0) + 1
            counts[title] = ordinal
            return {window, app, icon, appName, title, ordinal}
        })
        for (const item of items)
            item.detail = counts[item.title] > 1 ? item.appName + " · " + item.ordinal : ""
        return items
    }

    x: Math.max(0, Math.min(parent.width - width, strip.x + (anchor?.center ?? 0) - width / 2))
    y: strip.y + strip.height
    width: Math.min(292, parent.width)
    height: card.height + card.y
    enabled: visible
    visible: allowed && opacity > 0 && windows.length > 0
    opacity: 0
    transform: Scale {
        origin.x: root.strip.x + (root.anchor?.center ?? 0) - root.x
        origin.y: 0
        xScale: Style.reduced ? 1 : 0.97 + 0.03 * root.opacity
        yScale: xScale
    }
    Behavior on opacity {
        id: fade
        NumberAnimation {
            duration: root.open && !Style.reduced ? Style.navigationMs : Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    onOpacityChanged: if (!opacity && !open) anchor = null
    onAllowedChanged: if (!allowed) dismiss(true)
    onWindowsChanged: if (!windows.length) dismiss(true)
    onCandidateChanged: {
        delay.stop()
        if (!candidate) {
            if (open && !hover.hovered) grace.restart()
        } else {
            grace.stop()
            if (open || opacity > 0) show()
            else delay.restart()
        }
    }

    function show(chip = candidate) {
        if (!allowed || !chip || !chip.occupied || chip === suppressed) return
        const changed = anchor !== chip
        anchor = chip
        open = true
        opacity = 1
        if (changed) {
            motion.stop()
            list.positionViewAtBeginning()
        }
    }
    function dismiss(immediate = false) {
        delay.stop()
        grace.stop()
        fade.enabled = !immediate
        open = false
        opacity = 0
        fade.enabled = true
    }
    Connections {
        target: root.strip
        function onHoveredChipChanged() {
            if (root.strip.hoveredChip !== root.suppressed) root.suppressed = null
        }
        function onSwitching(destination: int) {
            root.suppressed = root.strip.hoveredChip?.number === destination ? root.strip.hoveredChip : null
            root.dismiss(true)
            if (root.candidate) delay.restart()
        }
    }
    Timer { id: delay; interval: 350; onTriggered: root.show() }
    Timer { id: grace; interval: 160; onTriggered: root.dismiss() }
    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (hovered) {
                grace.stop()
                if (!root.open && root.opacity > 0) root.show(root.anchor)
            } else if (!root.candidate && root.open) grace.restart()
        }
    }

    PopupShadow {
        options: ({shadow_blur: 16, shadow_offset: 5})
        anchors.fill: card
        radius: card.radius
    }
    Rectangle {
        id: card
        y: 8
        width: parent.width
        height: 38 + list.height
        radius: 16
        color: Style.paper
        Text {
            x: 16; y: 9
            font.family: Style.family
            font.pixelSize: 11
            color: Style.muted
            text: "Workspace " + (root.anchor?.number ?? "")
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: 9
            font.family: Style.family
            font.pixelSize: 11
            color: Style.muted
            text: root.windows.length + (root.windows.length === 1 ? " window" : " windows")
        }
        ListView {
            id: list
            x: 8; y: 30
            width: parent.width - 16
            height: root.entries.slice(0, 5).reduce((height, entry) => height + (entry.detail ? 52 : 36), 0)
            model: root.windows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            PanelScroll on contentY { id: motion; speed: root.strip.trackpadSpeed }
            delegate: PanelButton {
                id: row
                required property var modelData
                required property int index
                readonly property var window: modelData
                readonly property var entry: root.entries[index] ?? ({title: "", detail: "", app: ""})
                width: list.width; height: entry.detail ? 52 : 36
                tones: Style
                actionId: window?.address || ""
                hoverEnabled: listHover.hoverEnabled
                color: Qt.alpha(Style.ink, Style.rowHoverOpacity * highlight)
                label: entry.title + (entry.detail ? ", " + entry.detail : "")
                labelOpacity: 0
                onActivated: {
                    const target = window
                    root.dismiss(true)
                    if (target) root.strip.focusWindow(target)
                }
                onActiveFocusChanged: if (activeFocus) listHover.keyboardNavigation = true
                Glyph {
                    x: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    choices: [row.entry.icon, row.entry.app, row.entry.app.toLowerCase()].filter(Boolean).map(name => "app:" + name)
                    fallback: row.entry.app && /^[a-z0-9]/i.test(row.entry.app) ? row.entry.app[0].toUpperCase() : "□"
                    tint: Style.muted
                    size: 18
                }
                PanelHint {
                    tones: Style
                    label: row.label
                    requested: (title.truncated || detail.truncated) && row.hovered && !row.pressed && !motion.scrolling
                }
                Column {
                    x: 37; width: parent.width - x - 22
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text {
                        id: title
                        width: parent.width
                        text: row.entry.title
                        textFormat: Text.PlainText
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        color: Style.ink
                        font.family: Style.family
                        font.pixelSize: 13
                    }
                    Text {
                        id: detail
                        visible: !!row.entry.detail
                        width: parent.width
                        text: row.entry.detail
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: Style.muted
                        font.family: Style.family
                        font.pixelSize: 11
                    }
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.rightMargin: Style.rowInset
                    anchors.verticalCenter: parent.verticalCenter
                    width: 5; height: 5; radius: 2.5
                    color: Style.accent
                    visible: root.anchor?.lastUsed === row.window
                }
            }
            ListHover { id: listHover; scrollBehavior: motion }
        }
    }
}

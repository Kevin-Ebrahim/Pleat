pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import ".."

Item {
    id: root
    required property Workspaces strip
    required property bool available
    readonly property bool allowed: available && strip.visible && strip.skin.preview !== "none"
    readonly property WorkspaceChip candidate: allowed && strip.hoveredChip?.occupied ? strip.hoveredChip : null
    property WorkspaceChip anchor: null
    property bool open: false
    readonly property var windows: anchor?.windows ?? []

    x: Math.max(0, Math.min(parent.width - width, strip.x + (anchor?.center ?? 0) - width / 2))
    y: strip.y + strip.height
    width: Math.min(292, parent.width)
    height: card.height + card.y
    enabled: open
    visible: allowed && opacity > 0 && windows.length > 0
    opacity: open ? 1 : 0
    transform: Scale {
        origin.x: root.strip.x + (root.anchor?.center ?? 0) - root.x
        origin.y: 0
        xScale: Style.reduced ? 1 : 0.97 + 0.03 * root.opacity
        yScale: xScale
    }
    Behavior on opacity {
        NumberAnimation {
            duration: root.open && !Style.reduced ? Style.navigationMs : Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    onOpacityChanged: if (!opacity && !open) anchor = null
    onAllowedChanged: if (!allowed) dismiss()
    onWindowsChanged: if (!windows.length) dismiss()
    onCandidateChanged: {
        delay.stop()
        if (!candidate) {
            if (open && !hover.hovered) grace.restart()
        } else if (!cooldown.running) {
            grace.stop()
            if (open) show()
            else delay.restart()
        }
    }

    function show() {
        if (!candidate) return
        anchor = candidate
        open = true
        motion.stop()
        list.positionViewAtBeginning()
    }
    function dismiss() {
        delay.stop()
        grace.stop()
        open = false
    }
    Connections {
        target: root.strip
        function onSwitching() {
            root.dismiss()
            cooldown.restart()
        }
    }
    Timer { id: delay; interval: 350; onTriggered: root.show() }
    Timer { id: grace; interval: 160; onTriggered: root.dismiss() }
    Timer { id: cooldown; interval: 350 }
    HoverHandler {
        id: hover
        onHoveredChanged: {
            if (hovered) grace.stop()
            else if (!root.candidate && root.open) grace.restart()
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
        height: 48 + list.height
        radius: 16
        color: Style.paper
        Text {
            x: 16; y: 12
            font.family: Style.family
            font.pixelSize: 13
            font.bold: true
            color: Style.ink
            text: "Workspace " + (root.anchor?.number ?? "")
        }
        Text {
            anchors.right: parent.right
            anchors.rightMargin: 16
            y: 13
            font.family: Style.family
            font.pixelSize: 12
            color: Style.muted
            text: root.windows.length + (root.windows.length === 1 ? " window" : " windows")
        }
        ListView {
            id: list
            x: 8; y: 38
            width: parent.width - 16
            height: Math.min(5, count) * 36
            model: root.windows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            PanelScroll on contentY { id: motion; speed: root.strip.trackpadSpeed }
            delegate: PanelButton {
                id: row
                required property var modelData
                readonly property string app: modelData?.wayland?.appId || modelData?.lastIpcObject?.class || ""
                readonly property var desktop: app && DesktopEntries.applications.values.length
                    ? DesktopEntries.heuristicLookup(app) : null
                width: list.width; height: 36
                tones: Style
                hoverEnabled: !motion.scrolling
                label: modelData?.title || desktop?.name || app || "Window"
                labelOpacity: 0
                onActivated: {
                    root.dismiss()
                    if (modelData) root.strip.focusWindow(modelData)
                }
                Glyph {
                    x: 9
                    anchors.verticalCenter: parent.verticalCenter
                    choices: [row.desktop?.icon, row.app, row.app.toLowerCase()].filter(Boolean).map(name => "app:" + name)
                    fallback: row.app && /^[a-z0-9]/i.test(row.app) ? row.app[0].toUpperCase() : "□"
                    tint: Style.accent
                    size: 18
                }
                PanelHint {
                    tones: Style
                    label: row.label
                    requested: title.truncated && row.hovered && !row.pressed && !motion.scrolling
                }
                Text {
                    id: title
                    x: 37; width: parent.width - x - 9
                    anchors.verticalCenter: parent.verticalCenter
                    text: row.label
                    textFormat: Text.PlainText
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    color: colorFade.value
                    ColorFade {
                        id: colorFade
                        motionEnabled: row.hoverEnabled && !row.activeFocus
                        target: row.modelData?.activated ? Style.accent : row.hovered ? Style.ink : Style.muted
                    }
                    font.family: Style.family
                    font.pixelSize: 13
                }
            }
        }
    }
}

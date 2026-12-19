pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import "../.."
import "TrayText.js" as TrayText

MouseArea {
    id: root
    required property TrayState tray
    required property SystemTrayItem entry
    enabled: !!entry
    property bool inBar: false
    property bool showHover: true
    readonly property var tones: inBar ? Style : tray.tones
    readonly property string name: TrayText.title(entry) || "Unknown app"
    readonly property bool attention: entry?.status === Status.NeedsAttention
    readonly property string hint: [name, TrayText.tooltip(entry?.tooltipTitle), TrayText.tooltip(entry?.tooltipDescription),
        attention ? "Needs attention" : ""].filter((s, i, all) => s && all.indexOf(s) === i).join("\n")
    readonly property int iconSize: inBar ? Math.min(height - 6, tray.spec.size ?? 20) : 28
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.description: hint
    Accessible.onPressAction: tray.activate(entry, Qt.LeftButton)
    onClicked: mouse => tray.activate(entry, mouse.button)
    Keys.onReturnPressed: tray.activate(entry, Qt.LeftButton)
    Keys.onEnterPressed: tray.activate(entry, Qt.LeftButton)
    Keys.onSpacePressed: tray.activate(entry, Qt.LeftButton)
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) {
            event.accepted = true
            tray.menuRequested(entry)
        }
    }

    PressFace {
        id: face
        anchors.centerIn: parent
        width: root.inBar ? Math.min(root.width, height) : root.width
        height: root.inBar ? root.height - 6 : root.height
        down: root.pressed && root.containsMouse
        motionEnabled: root.tray.tones.motionEnabled
        radius: root.inBar ? height / 2 : 9
        color: fill.value
        ColorFade {
            id: fill
            target: root.showHover && root.containsMouse ? root.tones.line : "transparent"
            motionEnabled: face.motionEnabled && root.showHover
        }
        TrayIcon {
            id: appIcon
            width: root.iconSize; height: width
            anchors.horizontalCenter: parent.horizontalCenter
            y: (parent.height - height - (root.inBar ? 0 : 18)) / 2
            source: root.entry ? root.entry.icon : ""
            Glyph {
                anchors.centerIn: parent
                visible: !appIcon.available
                family: root.tones.family
                tint: root.tones.ink
                size: root.iconSize * 0.8
                choices: ["app:" + (root.entry?.id || ""), "󰀻"]
                fallback: "□"
            }
            UnreadDot {
                outlined: true
                visible: root.attention
                x: parent.width - width * 0.65
                y: -height * 0.25
            }
        }
        Text {
            visible: !root.inBar
            y: appIcon.y + appIcon.height + 4
            width: parent.width - 4
            anchors.horizontalCenter: parent.horizontalCenter
            text: root.name
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            maximumLineCount: 1
            horizontalAlignment: Text.AlignHCenter
            font.family: root.tones.family
            font.pixelSize: 11
            color: root.tones.ink
        }
        Glyph {
            visible: !root.inBar && root.tray.isPinned(root.entry)
            x: 2; y: 4
            family: root.tones.family
            icon: "󰐃"
            fallback: "•"
            tint: root.tones.accent
            size: 11
        }
    }
    FocusRing { tones: root.tones }
    PanelHint {
        tones: root.tones
        label: root.hint
        requested: root.showHover && root.containsMouse && !root.pressed
        topBoundary: root
    }
}

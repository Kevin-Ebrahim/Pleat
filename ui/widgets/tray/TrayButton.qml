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
    property bool menuOpen: false
    property bool showHover: true
    property bool hintsEnabled: true
    readonly property var tones: inBar ? Style : tray.tones
    readonly property string name: TrayText.title(entry) || "Unknown app"
    readonly property bool attention: entry?.status === Status.NeedsAttention
    readonly property string hint: inBar ? [name, details].filter(Boolean).join("\n") : caption.truncated ? name : ""
    readonly property string details: {
        const lines = [TrayText.tooltip(entry?.tooltipTitle), TrayText.tooltip(entry?.tooltipDescription),
            attention ? "Needs attention" : ""]
        return lines.filter((text, i) => text && lines.indexOf(text) === i
            && TrayText.line(text) !== name).join("\n")
    }
    readonly property int iconSize: inBar ? Math.min(face.height, tray.spec.size ?? 20) : 28
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    signal menuRequested(bool byPointer)
    readonly property bool highlighted: showHover && hover.hovered
    HoverHandler {
        id: hover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        cursorShape: Qt.PointingHandCursor
    }
    Accessible.role: Accessible.Button
    Accessible.name: name
    Accessible.description: details
    function activate(button = Qt.LeftButton, pointer = false) {
        if (!entry) return
        if (button === Qt.RightButton || (button === Qt.LeftButton && entry.onlyMenu))
            menuRequested(pointer)
        else tray.activate(entry, button, pointer)
    }
    Accessible.onPressAction: activate()
    onClicked: mouse => activate(mouse.button, true)
    Keys.onReturnPressed: activate()
    Keys.onEnterPressed: activate()
    Keys.onSpacePressed: activate()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Menu || (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier)) {
            event.accepted = true
            activate(Qt.RightButton)
        }
    }

    PressFace {
        id: face
        anchors.centerIn: parent
        width: root.inBar ? Math.min(root.width, height) : root.width
        height: root.inBar ? root.height - 2 * Style.pillInset : root.height
        compact: true
        down: root.pressed && root.containsMouse
        motionEnabled: root.tray.tones.motionEnabled
        radius: root.inBar ? height / 2 : 9
        color: fill.value
        ColorFade {
            id: fill
            target: root.menuOpen ? Style.paint(root.tray, false, true, false).background
                : !root.highlighted ? "transparent"
                : root.inBar ? root.tones.line : Qt.alpha(root.tones.ink, 0.09)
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
                visible: appIcon.missing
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
            id: caption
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
            color: labelFade.value
            ColorFade {
                id: labelFade
                target: root.highlighted || root.activeFocus ? root.tones.ink : root.tones.muted
                motionEnabled: face.motionEnabled && root.showHover && !root.activeFocus
            }
        }
    }
    TrayPin {
        id: pin
        tray: root.tray
        entry: root.entry
        compact: true
        width: 20; height: 20
        size: 12
        activeFocusOnTab: false
        visible: !root.inBar && !!root.tray.key(root.entry) && (accented || root.highlighted || pressed)
        hoverEnabled: root.showHover
    }
    FocusRing { tones: root.tones }
    PanelHint {
        tones: root.tones
        label: root.hint
        requested: root.hintsEnabled && root.highlighted && !root.pressed && !pin.hovered && !pin.pressed
        useWindowBounds: true
        topBoundary: root
    }
}

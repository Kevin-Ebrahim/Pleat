pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Quickshell
import ".."
import "../components"
import "audio"
import "battery"
import "bluetooth"
import "brightness"
import "media"
import "network"
import "nightlight"
import "notifications"
import "time"
import "quickaccess"
import "resources"
import "tray"
import "weather"

PopupTarget {
    id: root
    property bool twelveHour: false
    required property bool popupOpen
    signal popupRequested(string id, bool immediate)
    readonly property alias clockLabel: label
    property bool dynamicClock: false
    readonly property bool clock: spec.source === "clock"
    readonly property bool counter: spec.source === "timer" || spec.source === "stopwatch"

    provider: backend.item as WidgetState
    readonly property ResourceState resourceProvider: provider as ResourceState
    readonly property bool resourceFace: (resourceProvider?.metrics.length ?? 0) > 1
    readonly property bool active: provider?.active ?? false
    readonly property TrayState tray: provider as TrayState
    readonly property real pinWidth: (pins.item as Item)?.implicitWidth ?? 0
    readonly property bool unread: tray?.attention ?? (provider as NotificationsState)?.unread ?? false
    readonly property bool failed: provider?.failed ?? false
    readonly property string displayedIcon: glyph.selected || glyph.fallback
    readonly property int pillInset: Style.pillInset
    // Keep the hit target stable when hover or pressed styles change the radius.
    readonly property real hitRadius: Math.min(pill.width / 2, pill.height / 2, spec.radius ?? pill.baseRadius)
    readonly property TrayPanel trayPanel: page?.trayPanel ?? null
    readonly property var activePin: popupOpen && tray?.isPinned(trayPanel?.selected) ? trayPanel.selected : null
    readonly property var paint: Style.paint(provider, !dynamicClock && pointer.containsMouse, popupOpen && !activePin, pointer.pressed && pointer.containsMouse)
    readonly property int cellWidth: spec.padding === undefined ? Style.diameter
        : Math.max(30, glyph.size + 6 + spec.padding * 2)
    readonly property real iconCenter: clock || counter ? width / 2 : face.x + glyph.x + glyph.width / 2
    // Keep the anchor in bar coordinates while pin changes reflow the widget.
    onPopupOpenChanged: if (popupOpen && trayPanel) trayPanel.gridCenter = x + iconCenter
    readonly property real popupCenter: trayPanel && trayPanel.center >= 0 ? trayPanel.center - x : iconCenter
    readonly property bool interactive: Object.values(spec.interactions).some(value => value !== "none")
    visible: provider?.available ?? false
    height: Style.diameter
    width: resourceFace ? resourceRow.implicitWidth : clock ? (spec.padding === undefined ? Math.max(86, label.width + 40) : label.width + 2 * spec.padding)
         : label.text ? label.x + label.width + pillInset + (spec.padding ?? Style.pillLabelPadding) : pinWidth + cellWidth
    opacity: paint.opacity ?? 1

    Loader {
        id: backend
        sourceComponent: {
            switch (root.spec.source) {
            case "clock":
            case "calendar": return dates
            case "timer": return timer
            case "stopwatch": return stopwatch
            case "world-clock": return world
            case "audio": return audio
            case "brightness": return brightness
            case "bluetooth": return bluetooth
            case "media": return media
            case "network": return network
            case "night-light": return root.spec.missing_omarchy ? null : nightLight
            case "notifications": return notifications
            case "battery": return battery
            case "weather": return weather
            case "quick-access": return quickAccess
            case "resources": return resourceState
            case "tray": return systemTray
            default: return root.spec.activity ? customActivity : command
            }
        }
    }
    Component {
        id: dates
        ClockState {
            spec: root.spec
            anchor: calendar ? (root.islandPage.selected ? root.islandPage : root.page).host.anchor?.provider ?? null : null
        }
    }
    Component { id: timer; TimerState { spec: root.spec } }
    Component { id: stopwatch; StopwatchState { spec: root.spec } }
    Component { id: world; WorldClockState { spec: root.spec; twelveHour: root.twelveHour } }
    Component { id: audio; AudioState { spec: root.spec } }
    Component { id: brightness; BrightnessState { spec: root.spec } }
    Component { id: bluetooth; BluetoothState { spec: root.spec } }
    Component { id: media; MediaState { spec: root.spec } }
    Component { id: network; NetworkState { spec: root.spec } }
    Component { id: notifications; NotificationsState { spec: root.spec } }
    Component {
        id: quickAccess
        QuickAccessState { spec: root.spec; barWindow: root.QsWindow.window }
    }
    Component { id: resourceState; ResourceState { spec: root.spec } }
    Component {
        id: systemTray
        TrayState {
            spec: root.spec
            onDismissRequested: pointer => root.page.host.dismiss(!pointer)
            onMenuRequested: (item, pointer, pinCenter) => {
                const opening = !root.page.selected || !root.page.host.opened
                if (opening) root.popupRequested(root.spec.id, !pointer)
                const panel = root.page.panel as TrayPanel
                if (panel) panel.showMenu(item, pointer, root.x + (pinCenter < 0 ? root.iconCenter : pinCenter), opening)
            }
        }
    }
    Loader {
        id: pins
        active: !!root.tray?.pinned.length
        sourceComponent: Row {
            Repeater {
                model: ScriptModel { values: root.tray?.pinned ?? [] }
                delegate: TrayButton {
                    required property var modelData
                    tray: root.tray
                    entry: modelData
                    inBar: true
                    menuOpen: root.activePin === entry
                    hintsEnabled: !root.popupOpen
                    width: root.cellWidth
                    height: root.height
                }
            }
        }
    }
    Component { id: battery; BatteryState { spec: root.spec } }
    Component { id: weather; WeatherState { spec: root.spec } }
    Component { id: nightLight; NightLightState { spec: root.spec } }
    Component { id: customActivity; CustomActivity { spec: root.spec } }
    Component { id: command; CommandState { spec: root.spec } }

    function click(gesture, byPointer = false) {
        if (gesture === "right" && resourceProvider && spec.interactions.right === "action" && !resourceProvider.shortcut) return
        const binding = spec.interactions[gesture]
        if (binding === "popup") popupRequested(spec.id, !byPointer && (!!tray || spec.source === "quick-access"))
        else if (binding?.startsWith("popup:")) popupRequested(binding.slice(6), false)
        else if (binding === "action") {
            provider.pointerActivation = byPointer
            try { provider.trigger() }
            finally { provider.pointerActivation = false }
        }
    }

    Loader {
        id: resourceRow
        active: root.resourceFace
        sourceComponent: ResourceFace {
            source: root.resourceProvider
            popupOpen: root.popupOpen
            onClicked: gesture => root.click(gesture, true)
        }
    }
    PressFace {
        id: face
        visible: !root.resourceFace
        anchors.fill: parent
        anchors.leftMargin: root.pinWidth
        down: pointer.pressed && pointer.containsMouse
        motionEnabled: root.provider?.tones.motionEnabled ?? true
        Surface {
            id: pill
            anchors.centerIn: parent
            width: parent.width - 2 * root.pillInset
            height: parent.height - 2 * root.pillInset
            skin: root.paint
            baseColor: Qt.alpha(Style.line, 0)
            ColorFade { id: topFade; target: pill.topFill; motionEnabled: face.motionEnabled }
            ColorFade { id: bottomFade; target: pill.bottomFill; motionEnabled: face.motionEnabled }
            color: topFade.value
            bottomColor: bottomFade.value
        }
        SwapGlyph {
            id: glyph
            alternate: root.active
            animate: face.motionEnabled && ((root.provider as AudioState)?.playback.animateMute
                ?? ["notifications", "night-light"].includes(root.spec.source))
            visible: !root.clock
            x: label.text ? root.pillInset + (root.spec.padding ?? Style.pillIconPadding) : (root.cellWidth - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            choices: root.provider?.iconChoices ?? []
            fallback: root.provider?.fallback ?? ""
            size: root.spec.size ?? 18
            family: root.spec.font ?? Style.family
            tint: tintFade.value
            ColorFade {
                id: tintFade
                motionEnabled: face.motionEnabled && !root.popupOpen
                target: root.paint.color ?? Style.ink
            }
            opacity: root.failed && root.spec.states?.failed?.opacity === undefined ? 0.4 : 1
        }
        Loader {
            active: !!root.tray || root.spec.source === "notifications"
            x: glyph.x + glyph.width - width * 0.65
            y: glyph.y - height * 0.25
            sourceComponent: UnreadDot {
                outlined: true
                opacity: root.unread ? 1 : 0
                scale: Style.reduced ? 1 : 0.55 + opacity * 0.45
                Behavior on opacity {
                    enabled: face.motionEnabled && root.unread
                    NumberAnimation { duration: Style.buttonMs; easing.type: Easing.OutCubic }
                }
            }
        }
        TextMetrics {
            id: labelSize
            font: label.font
            text: label.text && (root.resourceProvider || root.spec.source === "battery" || root.spec.source === "brightness") ? "100%"
                : label.text && root.spec.source === "weather" ? "-88°"
                : root.clock || root.counter ? label.text.replace(/[0-9]/g, "8") : label.text
        }
        Text {
            id: label
            // Reserve the same space across track changes, including short titles.
            width: root.spec.source === "media" ? 10 * font.pixelSize : labelSize.advanceWidth
            horizontalAlignment: root.spec.source === "media" ? Text.AlignLeft : Text.AlignHCenter
            textFormat: Text.PlainText
            elide: Text.ElideRight
            maximumLineCount: 1
            anchors.verticalCenter: parent.verticalCenter
            x: root.clock ? (parent.width - width) / 2 : glyph.x + (root.spec.padding === undefined ? Math.max(18, glyph.size) : glyph.size)
               + (root.spec.gap ?? Style.pillLabelGap)
            font.family: root.spec.font ?? Style.family
            font.pixelSize: root.spec.font_size ?? (root.clock ? 15 : 13)
            font.weight: root.spec.font_weight ?? (root.clock ? Font.Bold : Font.Normal)
            font.letterSpacing: root.spec.letter_spacing ?? 0
            text: !root.clock && root.spec.show_label === false ? "" : root.provider?.suffix ?? ""
            color: colorFade.value
            ColorFade {
                id: colorFade
                motionEnabled: face.motionEnabled && !root.popupOpen
                target: (root.counter && root.active) || root.clock ? root.paint.color ?? Style.ink : root.paint.labelColor ?? Style.ink
            }
        }
    }
    MouseArea {
        id: pointer
        visible: !root.resourceFace
        anchors.fill: parent
        anchors.leftMargin: root.pinWidth
        enabled: root.clock || root.interactive || !!root.spec.states?.hover
        hoverEnabled: enabled && !root.dynamicClock
        Loader {
            active: root.clock && !root.dynamicClock && pointer.containsMouse && !root.popupOpen
            sourceComponent: ToolTip {
                parent: pointer
                visible: true
                delay: 450
                x: (pointer.width - width) / 2
                y: pointer.height + 6
                padding: 9
                background: Rectangle { radius: 9; color: Style.paper }
                contentItem: Text {
                    font.family: Style.family
                    font.pixelSize: 12
                    color: Style.ink
                    textFormat: Text.PlainText
                    text: root.provider?.data.date ?? ""
                }
            }
        }
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: root.interactive ? Qt.LeftButton | Qt.RightButton | Qt.MiddleButton : Qt.NoButton
        onClicked: mouse => root.click(mouse.button === Qt.LeftButton ? "left"
            : mouse.button === Qt.RightButton ? "right" : "middle", true)
        onWheel: wheel => {
            if (root.spec.interactions.scroll === "adjust") root.provider.scroll(wheel.angleDelta.y, !!(wheel.modifiers & Qt.ShiftModifier))
        }
        Accessible.name: root.clock ? label.text + ", " + (root.provider?.data.date ?? "")
                                    : (root.provider?.title ?? root.spec.id) + (root.unread ? (root.tray ? ", needs attention" : ", unread notifications") : "")
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.click("left")
    }
}

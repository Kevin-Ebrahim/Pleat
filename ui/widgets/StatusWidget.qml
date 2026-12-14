pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property var spec
    required property bool popupOpen
    required property PopupPage page
    signal popupRequested()

    readonly property WidgetState provider: backend.item as WidgetState
    readonly property bool active: provider?.active ?? false
    readonly property bool failed: provider?.failed ?? false
    readonly property string displayedIcon: glyph.selected || glyph.fallback
    readonly property int pillInset: 3
    // Keep the hit target stable when hover or pressed styles change the radius.
    readonly property real hitRadius: Math.min(pill.width / 2, pill.height / 2, spec.radius ?? pill.baseRadius)
    readonly property var paint: Style.paint(provider, pointer.containsMouse, popupOpen, pointer.pressed)
    readonly property int cellWidth: spec.padding === undefined ? Style.diameter
        : Math.max(30, glyph.size + 6 + spec.padding * 2)
    readonly property real iconCenter: label.text ? 3 + (spec.padding ?? 0) + glyph.size / 2 : cellWidth / 2
    readonly property bool interactive: Object.values(spec.interactions).some(value => value !== "none")
    visible: provider?.available ?? false
    height: Style.diameter
    width: label.text ? label.x + label.width + 3 + (spec.padding ?? 6) : cellWidth
    opacity: paint.opacity ?? 1

    Loader {
        id: backend
        sourceComponent: {
            switch (root.spec.source) {
            case "audio": return audio
            case "brightness": return brightness
            case "bluetooth": return bluetooth
            case "media": return media
            case "network": return network
            case "night-light": return nightLight
            case "notifications": return notifications
            case "battery": return battery
            default: return command
            }
        }
    }
    Component { id: audio; AudioState { spec: root.spec } }
    Component { id: brightness; BrightnessState { spec: root.spec } }
    Component { id: bluetooth; BluetoothState { spec: root.spec } }
    Component { id: media; MediaState { spec: root.spec } }
    Component { id: network; NetworkState { spec: root.spec } }
    Component { id: notifications; NotificationsState { spec: root.spec } }
    Component { id: battery; BatteryState { spec: root.spec } }
    Component { id: nightLight; NightLightState { spec: root.spec } }
    Component { id: command; CommandState { spec: root.spec } }

    function click(gesture) {
        const binding = spec.interactions[gesture]
        if (binding === "popup") popupRequested()
        else if (binding === "action") provider.trigger()
    }

    Surface {
        id: pill
        anchors.centerIn: parent
        width: parent.width - 2 * root.pillInset
        height: parent.height - 2 * root.pillInset
        skin: root.paint
        baseColor: "transparent"
        duration: 125
    }
    Glyph {
        id: glyph
        x: root.iconCenter - width / 2
        anchors.verticalCenter: parent.verticalCenter
        choices: root.provider?.iconChoices ?? []
        fallback: root.provider?.fallback ?? ""
        size: root.spec.size ?? 18
        family: root.spec.font ?? Style.family
        tint: root.paint.color ?? Style.ink
        opacity: root.failed && root.spec.states?.failed?.opacity === undefined ? 0.4
                 : pointer.pressed && root.spec.states?.pressed?.opacity === undefined ? 0.7 : 1
    }
    TextMetrics {
        id: labelSize
        font: label.font
        text: label.text && (root.spec.source === "battery" || root.spec.source === "brightness") ? "100%" : label.text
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
        x: glyph.x + (root.spec.padding === undefined ? Math.max(18, glyph.size) : glyph.size)
           + (root.spec.gap ?? 4)
        font.family: root.spec.font ?? Style.family
        font.pixelSize: root.spec.font_size ?? 13
        font.weight: root.spec.font_weight ?? Font.Normal
        font.letterSpacing: root.spec.letter_spacing ?? 0
        text: root.spec.show_label === false ? "" : root.provider?.suffix ?? ""
        color: root.paint.labelColor ?? Style.ink
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: root.interactive || !!root.spec.states?.hover
        hoverEnabled: enabled
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        acceptedButtons: root.interactive ? Qt.LeftButton | Qt.RightButton | Qt.MiddleButton : Qt.NoButton
        onClicked: mouse => root.click(mouse.button === Qt.LeftButton ? "left"
            : mouse.button === Qt.RightButton ? "right" : "middle")
        onWheel: wheel => {
            if (root.spec.interactions.scroll === "adjust") root.provider.scroll(wheel.angleDelta.y, !!(wheel.modifiers & Qt.ShiftModifier))
        }
        Accessible.name: root.provider?.title ?? root.spec.id
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.click("left")
    }
}

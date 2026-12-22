pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Shapes
import ".."
import "../components"

PopupTarget {
    id: root
    property bool twelveHour: false
    required property bool popupOpen
    signal popupRequested(string id, bool immediate)
    readonly property alias clockLabel: label
    property bool dynamicClock: false
    readonly property bool clock: spec.source === "clock"
    readonly property bool counter: ["timer", "stopwatch", "recording"].includes(spec.source)

    provider: backend.item as WidgetState
    readonly property bool active: provider?.active ?? false
    readonly property bool unread: provider?.attention ?? false
    readonly property bool failed: provider?.failed ?? false
    readonly property string displayedIcon: glyph.selected || root.provider?.symbolName || root.provider?.fallback || ""
    readonly property int pillInset: Style.pillInset
    // Keep the hit target stable when hover or pressed styles change the radius.
    readonly property real hitRadius: Math.min(pill.width / 2, pill.height / 2, spec.radius ?? pill.baseRadius)
    readonly property var leadingFace: leading.item
    readonly property var paint: Style.paint(provider, !dynamicClock && pointer.containsMouse,
        popupOpen && !leadingFace?.highlighted, pointer.pressed && pointer.containsMouse)
    readonly property int cellWidth: spec.padding === undefined ? Style.diameter
        : Math.max(30, glyph.size + 6 + spec.padding * 2)
    readonly property real iconCenter: clock || counter ? width / 2 : face.x + glyph.x + glyph.width / 2
    readonly property real popupCenter: leadingFace?.popupCenter ?? iconCenter
    readonly property bool interactive: Object.values(spec.interactions).some(value => value !== "none")
    visible: provider?.available ?? false
    height: Style.diameter
    width: backend.replacement ? replacement.implicitWidth : clock ? (spec.padding === undefined ? Math.max(86, label.width + 40) : label.width + 2 * spec.padding)
         : label.text ? label.x + label.width + pillInset + (spec.padding ?? Style.pillLabelPadding) : leading.implicitWidth + cellWidth
    opacity: paint.opacity ?? 1

    WidgetProvider { id: backend; slot: root }
    Loader { id: leading; sourceComponent: backend.leading }
    Loader { id: replacement; sourceComponent: backend.replacement }

    function click(gesture, byPointer = false) {
        const binding = spec.interactions[gesture]
        if (binding === "popup") popupRequested(spec.id, !byPointer)
        else if (binding?.startsWith("popup:")) popupRequested(binding.slice(6), !byPointer)
        else if (binding === "action") {
            if (gesture === "right" && !provider.rightActionEnabled) return
            provider.trigger(byPointer)
        }
    }

    PressFace {
        id: face
        visible: !backend.replacement
        anchors.fill: parent
        anchors.leftMargin: leading.implicitWidth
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
            animate: face.motionEnabled && !!root.provider?.animateIcon
            visible: !root.clock
            x: label.text ? root.pillInset + (root.spec.padding ?? Style.pillIconPadding) : (root.cellWidth - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            choices: root.provider?.iconChoices ?? []
            readonly property string path: root.provider?.symbolPath ?? ""
            fallback: path ? "" : root.provider?.fallback ?? ""
            Loader {
                anchors.centerIn: parent
                active: !!glyph.path && !glyph.selected
                sourceComponent: Shape {
                    width: 24; height: 24
                    scale: glyph.size / 24
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: glyph.tint
                        PathSvg { path: glyph.path }
                    }
                }
            }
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
            active: !!root.provider?.attentionText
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
            text: label.text && root.provider?.labelSample ? root.provider.labelSample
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
        visible: !backend.replacement
        anchors.fill: parent
        anchors.leftMargin: leading.implicitWidth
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
                                    : (root.provider?.title ?? root.spec.id) + (root.unread ? ", " + root.provider.attentionText : "")
        Accessible.role: Accessible.Button
        Accessible.onPressAction: root.click("left")
    }
}

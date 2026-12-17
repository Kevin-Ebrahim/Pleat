pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import ".."

ComboBox {
    id: root
    // The menu lives in the window overlay. Resolve its page from the trigger.
    readonly property PopupPage popupPage: {
        for (let item = parent; item; item = item.parent) {
            const page = item as PopupPage
            if (page) return page
        }
        return null
    }
    property WidgetState widget: popupPage?.widget ?? null
    required property var tones
    required property int selectedIndex
    currentIndex: selectedIndex
    property var describe: option => option
    property bool alignRight: false
    property bool showIndicator: true
    property bool inlineReveal: false
    property bool tintSelection: false
    property bool pending: false
    property bool pointerRequest: false
    onPendingChanged: if (pending) pointerRequest = pointerDismissal
    property real menuWidth: width
    property int optionHeight: 34
    property real maxVisibleOptions: 3.5
    property real menuOffset: 0
    property bool pointerDismissal: false
    property bool outsidePress: false
    Keys.onPressed: event => {
        pointerDismissal = outsidePress = false
        listHover.keyboardNavigation = true
        event.accepted = false
    }
    onEnabledChanged: if (!enabled) popup.close()
    hoverEnabled: true
    padding: 4
    spacing: 5
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    // A second press on the trigger bypasses the overlay's outside-press handler.
    TapHandler {
        id: press
        gesturePolicy: TapHandler.DragThreshold
        onPressedChanged: {
            if (pressed && menu.visible) root.pointerDismissal = true
            else if (!pressed) Qt.callLater(menu.clearPress)
        }
        onCanceled: menu.clearPress()
    }
    // ComboBox still considers the menu open during exit. Resume from the
    // visible frame if the user taps the selector again before it finishes.
    TapHandler {
        enabled: closing.running
        onTapped: {
            menu.resuming = true
            menu.initialScale = menu.scale
            menu.initialOpacity = menu.opacity
            Qt.callLater(menu.open)
        }
    }
    // Keep the trigger and keyboard ring fixed while the whole face moves.
    Binding { target: root.contentItem; property: "parent"; value: face }
    background: PressFace {
        id: face
        compact: true
        down: press.pressed
        motionEnabled: root.tones.motionEnabled
        radius: 8
        color: colorFade.value
        ColorFade {
            id: colorFade
            motionEnabled: root.tones.motionEnabled && !root.visualFocus
            target: menu.expanded ? Qt.tint(root.tones.line, Qt.alpha(root.tones.ink, 0.06))
                 : root.hovered ? root.tones.line : Qt.alpha(root.tones.line, 0)
        }
    }
    FocusRing {
        tones: root.tones
        radius: 8
        visible: root.visualFocus && !root.down
    }
    contentItem: Text {
        text: root.displayText
        PanelHint {
            tones: root.tones
            label: root.displayText
            requested: root.hovered && !root.down && (root.contentItem as Text)?.truncated === true
        }
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        font.family: root.tones.family
        font.pixelSize: 14
        color: root.tones.ink
    }
    indicator: Item {
        parent: face
        implicitWidth: 15
        implicitHeight: 15
        visible: root.showIndicator && (root.enabled || root.pending || spinner.opacity > 0)
        x: root.width - width - 4
        anchors.verticalCenter: parent.verticalCenter
        Spinner {
            id: spinner
            anchors.centerIn: parent
            active: root.pending
            animated: root.tones.motionEnabled && root.pointerRequest
            tones: root.tones
        }
        Glyph {
            opacity: 1 - spinner.opacity
            scale: Style.reduced ? 1 : 0.9 + 0.1 * opacity
            family: root.tones.family
            icon: "󰅀"
            fallback: "v"
            size: 15
            tint: root.tones.muted
            buttonIcon: true
            rotation: menu.expanded ? 180 : 0
            Behavior on rotation {
                enabled: root.tones.motionEnabled && !Style.reduced && !root.visualFocus && !root.pending
                NumberAnimation {
                    duration: menu.expanded ? Style.navigationMs : Style.dismissMs
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Style.feedbackEase
                }
            }
        }
    }

    popup: Popup {
        id: menu
        property bool above: false
        property bool resuming: false
        property real initialScale: 0.96
        property real initialOpacity: 0
        function clearPress() { root.pointerDismissal = root.outsidePress = false }
        Overlay.onPressed: {
            if (!visible) return
            root.outsidePress = true
            Qt.callLater(() => root.outsidePress = false)
        }
        onClosed: {
            clearPress()
            listHover.keyboardNavigation = false
            resuming = false
            initialScale = 0.96
            initialOpacity = 0
        }
        property real available: 140
        x: root.alignRight ? root.width - width : (root.width - width) / 2 + root.menuOffset
        y: above ? -height - 4 : root.height + 4
        width: root.menuWidth
        height: Math.min(available, Math.min(root.count, root.maxVisibleOptions) * root.optionHeight + 2 * padding)
        padding: 5
        transformOrigin: root.alignRight ? (above ? Popup.BottomRight : Popup.TopRight)
                                         : (above ? Popup.BottomLeft : Popup.TopLeft)
        // Qt draws the menu in the window overlay, outside the page's scroll clip.
        // Keep it inside Pleat's input region even on a short, scrolled page.
        property bool expanded: false
        onAboutToHide: expanded = false
        onAboutToShow: {
            expanded = true
            clearPress()
            const page = root.popupPage
            if (!page) return
            const top = root.mapToItem(page, 0, 0).y
            const bottom = page.height - top - root.height
            const fitsBelow = bottom >= root.count * root.optionHeight + 2 * padding + 10
            above = top > bottom && !fitsBelow
            available = Math.max(44, (above ? top : bottom) - 10)
        }
        enter: resuming || (root.tones.motionEnabled && !root.visualFocus) ? opening : null
        property Transition opening: Transition {
            NumberAnimation {
                property: "scale"; from: menu.initialScale; to: 1
                duration: Style.reduced ? 0 : Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
            NumberAnimation {
                property: "opacity"; from: menu.initialOpacity; to: 1
                duration: Style.reduced ? Style.feedbackMs : Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        exit: (root.pointerDismissal || root.outsidePress) && root.enabled && root.tones.motionEnabled !== false
            ? closing : null
        property Transition pointerExit: Transition {
            id: closing
            NumberAnimation {
                property: "opacity"; to: 0
                duration: Style.reduced ? Style.feedbackMs : Style.dismissMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
            NumberAnimation {
                property: "scale"; to: Style.reduced ? 1 : 0.98
                duration: Style.reduced ? 0 : Style.dismissMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        background: Rectangle {
            radius: 13
            color: Qt.tint(root.tones.paper, Qt.alpha(root.tones.ink, 0.08))
            border.color: Qt.alpha(root.tones.ink, 0.15)
        }
        contentItem: ListView {
            id: list
            ListHover { id: listHover; parent: list; scrollBehavior: motion }
            PanelScroll on contentY { id: motion; widget: root.widget }
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.delegateModel
            currentIndex: root.highlightedIndex
            highlightMoveDuration: 0
        }
    }
    delegate: ItemDelegate {
        id: option
        enabled: !closing.running
        TapHandler {
            gesturePolicy: TapHandler.DragThreshold
            onPressedChanged: {
                if (pressed) { motion.stop(); root.pointerDismissal = true }
                else Qt.callLater(menu.clearPress)
            }
            onCanceled: menu.clearPress()
        }
        required property var modelData
        required property int index
        readonly property bool selected: index === root.selectedIndex
        readonly property bool pointed: pointer.hovered && listHover.hoverEnabled
        readonly property var details: root.describe(modelData)
        width: ListView.view.width; height: root.optionHeight
        padding: 8
        text: details.label
        Accessible.description: details.subtitle ?? ""
        highlighted: root.highlightedIndex === index
        HoverHandler {
            id: pointer
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            cursorShape: Qt.PointingHandCursor
        }
        background: Rectangle {
            radius: 8
            color: optionFade.value
            ColorFade {
                id: optionFade
                motionEnabled: root.tones.motionEnabled && listHover.hoverEnabled && !root.visualFocus
                target: option.selected && root.tintSelection
                     ? Qt.alpha(root.tones.accent, option.pointed ? 0.26 : 0.14)
                     : Qt.alpha(root.tones.ink, option.pointed || (option.highlighted && root.visualFocus) ? Style.rowHoverOpacity : 0)
            }
            border.width: option.highlighted && root.visualFocus ? root.tones.focusWidth : 0
            border.color: root.tones.accent
        }
        contentItem: Item {
            Column {
                x: 24
                width: Math.max(0, parent.width - x - (option.details.statusIcon ? 40 : 20))
                anchors.verticalCenter: parent.verticalCenter
                RevealText {
                    id: caption
                    width: parent.width
                    tones: root.tones
                    revealEnabled: root.inlineReveal && option.pointed && !option.down
                    text: option.text
                    font.pixelSize: 13
                    color: option.selected ? root.tones.accent : root.tones.ink
                }
                RevealText {
                    id: subtitle
                    width: parent.width
                    tones: root.tones
                    revealEnabled: caption.revealEnabled
                    visible: !!text
                    text: option.details.subtitle ?? ""
                    font.pixelSize: 11
                }
            }
            PanelHint {
                tones: root.tones
                label: [option.text, subtitle.text].filter(Boolean).join("\n")
                requested: !root.inlineReveal && (caption.overflow || subtitle.overflow) && option.pointed && !option.down
            }
            Glyph {
                anchors.right: parent.right; anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                visible: !!icon
                family: root.tones.family
                icon: option.details.statusIcon ?? ""
                fallback: option.details.statusFallback ?? ""
                tint: root.tones.muted
                size: 14
            }
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                icon: option.details.icon
                fallback: option.details.fallback
                tint: caption.color
                size: 16
            }
            Glyph {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: option.selected
                family: root.tones.family
                icon: "󰄬"
                fallback: "✓"
                tint: root.tones.accent
                size: 16
            }
        }
    }
}

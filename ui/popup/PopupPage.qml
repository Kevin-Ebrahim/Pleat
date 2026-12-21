pragma ComponentBehavior: Bound
import QtQuick
import ".."

// Keep a page alive only while selected or fading. Reversing the switch
// reuses the same controls, including the current device and scroll offset.
Loader {
    id: page
    required property WidgetState widget
    required property bool selected
    required property PopupHost host
    property bool nativeOverride: false
    readonly property bool customPanel: !!options.qml && !nativeOverride
    property real previousWidth: 0
    readonly property TrayPanel trayPanel: panel as TrayPanel
    // A page can lay out its next view before the surface finishes resizing.
    readonly property real requestedWidth: trayPanel?.destinationWidth ?? options.width ?? Style.popupWidth
    readonly property real surfaceWidth: trayPanel?.surfaceWidth ?? host.targetWidth
    readonly property real inset: trayPanel?.padding ?? Style.popupInset
    width: selected ? Math.max(0, host.targetWidth - 2 * inset) : previousWidth
    height: Math.min(options.height ?? implicitHeight, host.maxHeight)
    // Keep the outgoing layout until the loader releases it. Switching back
    // at zero opacity would build the standalone panel on the final frame.
    readonly property bool joined: host.joined
    readonly property IslandHeader islandHeader: joined ? (host.trigger as BarClock)?.header ?? null : null
    property real bodyY: 0
    readonly property real transfer: selected || startBlend > 0 ? host.transfer : 1
    property real startX: 0
    property real startBlend: 0
    readonly property real blend: selected ? startBlend + (1 - startBlend) * transfer
                                           : startBlend * (1 - transfer)
    readonly property var tones: widget?.tones ?? Style
    readonly property var options: widget?.spec.popup ?? ({})

    // Ownership can outlive dismissal so a fold can reverse without rebuilding.
    readonly property bool presented: selected && host.opened
    active: !host.changingSurface && (selected || blend > 0)
    visible: blend > 0
    enabled: selected
    // Joined pages share a text origin. Hand off their ink around the
    // midpoint while the outer surface keeps moving continuously.
    opacity: joined ? Math.max(0, (blend - 0.55) / 0.45) : Style.reduced ? blend : blend * blend
    x: joined ? (parent.width - width) / 2
        : Style.reduced && !selected ? startX - host.x + inset
        : parent.width - width - inset
    transformOrigin: joined ? Item.Top : Item.TopRight
    scale: Style.popupScale(blend)

    property var panel: null
    onPanelChanged: {
        if (!panel) return
        if ("islandPage" in panel) panel.islandPage = page
        if ("presented" in panel) panel.presented = Qt.binding(() => page.presented)
    }
    readonly property var surfaceSkin: panel?.panelBackground
        ? Object.assign({}, options, {background: panel.panelBackground}) : options
    readonly property bool headerless: widget instanceof TrayState && !customPanel
    property real bodyLimit: Infinity
    sourceComponent: Item {
        id: layout
        readonly property real headerHeight: page.joined && header.item ? 40 : 0
        readonly property real chromeHeight: page.joined ? 22 + headerHeight : page.headerless ? 2 * page.inset : 80
        implicitHeight: body.implicitHeight + chromeHeight
        Binding {
            target: page; property: "bodyLimit"
            value: Math.min(page.options.height ?? page.host.maxHeight, page.host.maxHeight) - layout.chromeHeight
        }
        // Keep both shadows behind all pages, including their overlap.
        PopupShadow {
            options: page.options
            parent: page.host
            z: -1
            visible: Style.reduced && !page.joined && page.visible
            opacity: page.opacity
            x: page.x + surface.x
            width: surface.width
            height: surface.height
            radius: surface.radius
        }
        Surface {
            id: surface
            visible: Style.reduced && !page.joined
            skin: page.surfaceSkin
            x: -page.inset; width: parent.width + 2 * page.inset; height: parent.height
            baseRadius: Style.popupRadius
            PopupCloseButton {
                visible: !page.headerless
                tones: page.tones
                title: page.widget?.title ?? ""
                enabled: page.selected && page.blend >= 0.5
                onDismissed: immediate => page.host.dismiss(immediate)
            }
        }
        Loader {
            id: header
            y: page.joined ? 5 : 14; height: 32
            width: parent.width - (page.joined ? 0 : 36)
            sourceComponent: page.panel?.panelHeader ?? null
        }
        PanelTitle {
            tones: page.tones
            visible: !page.joined && !page.headerless && !header.item
            y: header.y; height: header.height
            width: header.width
            text: page.widget?.title ?? ""
        }
        Flickable {
            id: scroll
            Binding { target: page; property: "bodyY"; value: scroll.y - scroll.contentY }
            PanelScroll on contentY { id: motion; widget: page.widget }
            readonly property alias panelScroll: motion
            y: page.joined ? 8 + parent.headerHeight : page.headerless ? parent.chromeHeight / 2 : 59
            // Let shadows reach into the side padding without widening the controls.
            x: -Style.hoverGlowBlur
            width: parent.width + 2 * Style.hoverGlowBlur
            height: parent.height - y - (page.joined ? 6 : page.headerless ? page.inset : 13)
            contentWidth: width
            contentHeight: body.implicitHeight + (page.headerless && !page.joined ? 0 : 8)
            boundsBehavior: Flickable.StopAtBounds
            // The host clips the outgoing tray menu while the grid already has its narrower layout.
            clip: !page.trayPanel?.outgoing || Style.reduced
            readonly property Item focusedControl: body.activeFocus ? Window.activeFocusItem : null
            onFocusedControlChanged: revealFocus()
            onHeightChanged: revealFocus()
            onContentHeightChanged: returnToBounds()

            function revealFocus() {
                let item = focusedControl
                if (!item || item.height > height) return
                // A list positions its own rows. Their coordinates can be far
                // outside its viewport while keyboard focus changes.
                for (let node = item.parent; node && node !== contentItem; node = node.parent) {
                    if (node instanceof ListView && node.height <= height) item = node
                }
                const top = item.mapToItem(contentItem, 0, 0).y
                const bottom = top + item.height
                motion.stop()
                cancelFlick()
                if (top < contentY) contentY = Math.max(0, top)
                // Focus can reach the final row while the page is still growing.
                // Scrolling past the current bounds would make the header jump.
                else if (bottom > contentY + height)
                    contentY = Math.min(bottom - height, Math.max(0, contentHeight - height))
            }

            Loader {
                id: body
                Binding { target: page; property: "panel"; value: body.item }
                x: Style.hoverGlowBlur
                width: page.width
                sourceComponent: {
                    if (!page.widget) return null
                    if (page.joined && page.widget.compactPanel) return page.widget.compactPanel
                    return page.customPanel ? custom : page.widget.panel ?? standard
                }
            }
        }
    }

    Component {
        id: standard
        ControlPanel { widget: page.widget }
    }

    Component {
        id: custom
        Item {
            implicitHeight: view.failed ? 40 : view.panelHeight
            WidgetLoader {
                id: view
                width: parent.width
                role: "popup"
                widget: page.widget
                path: page.options.qml ?? ""
            }
            Text {
                visible: view.failed
                text: "Unable to load panel"
                font.family: page.tones.family
                color: page.tones.muted
            }
        }
    }
}

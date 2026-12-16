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
    property real previousWidth: 0
    // Keep the outgoing layout until the loader releases it. Switching back
    // at zero opacity would build the standalone panel on the final frame.
    readonly property bool joined: host.joined
    // Room lost at each edge while the island is narrower than its page.
    readonly property real foldInset: joined ? Math.max(0, (width - host.width) / 2 + 8) : 0
    property real scrollOffset: 0
    readonly property real transfer: selected || startBlend > 0 ? host.transfer : 1
    property real startX: 0
    property real startBlend: 0
    readonly property real blend: selected ? startBlend + (1 - startBlend) * transfer
                                           : startBlend * (1 - transfer)
    readonly property var tones: widget?.tones ?? Style
    readonly property var options: widget?.spec.popup ?? ({})

    active: !host.changingSurface && (selected || blend > 0)
    visible: blend > 0
    enabled: selected
    // Joined pages share a text origin. Hand off their ink around the
    // midpoint while the outer surface keeps moving continuously.
    opacity: joined ? Math.max(0, (blend - 0.55) / 0.45) : Style.reduced ? blend : blend * blend
    x: joined ? (parent.width - width) / 2 : Style.reduced && !selected ? startX - host.x + 21 : parent.width - width - 21
    transformOrigin: joined ? Item.Top : Item.TopRight
    scale: Style.reduced ? 1 : 0.95 + 0.05 * blend

    sourceComponent: Item {
        readonly property real headerHeight: page.joined && header.item ? 40 : 0
        implicitHeight: body.implicitHeight + (page.joined ? 22 + headerHeight : 80)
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
            skin: page.options
            x: -21; width: parent.width + 42; height: parent.height
            baseRadius: 21
            PopupCloseButton {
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
            readonly property var panel: body.item
            sourceComponent: page.joined && page.widget?.spec.source === "clock" && !panel?.searching ? null : panel?.panelHeader ?? null
        }
        Text {
            visible: !page.joined && !header.item
            y: 14; height: 32
            width: parent.width - 36
            verticalAlignment: Text.AlignVCenter
            text: page.widget?.title ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: page.tones.family
            font.pixelSize: 17
            font.bold: true
            color: page.tones.ink
        }
        Flickable {
            id: scroll
            Binding { target: page; property: "scrollOffset"; value: scroll.contentY }
            PanelScroll on contentY { id: motion; widget: page.widget }
            readonly property alias panelScroll: motion
            y: page.joined ? 8 + parent.headerHeight : 59
            width: parent.width
            height: parent.height - y - (page.joined ? 6 : 13)
            contentWidth: width
            contentHeight: body.implicitHeight + 8
            boundsBehavior: Flickable.StopAtBounds
            clip: true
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
                width: parent.width
                Binding {
                    target: body.item as IslandPlayer
                    when: !!target
                    property: "foldInset"
                    value: page.foldInset
                }
                sourceComponent: {
                    if (!page.widget) return null
                    if (page.joined && page.widget.compactPanel) return page.widget.compactPanel
                    return page.options.qml ? custom : page.widget.panel ?? standard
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
            implicitHeight: view.status === Loader.Error ? 40 : view.implicitHeight
            Loader {
                id: view
                width: parent.width
                property string path: page.options.qml ?? ""
                onPathChanged: if (path) setSource(path, {widget: page.widget})
            }
            Text {
                visible: view.status === Loader.Error
                text: "Unable to load panel"
                font.family: page.tones.family
                color: page.tones.muted
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

NavigablePanel {
    id: root
    required property var access
    property PopupPage islandPage
    readonly property real availableHeight: islandPage?.bodyLimit ?? Infinity
    readonly property int rowHeight: category === 2 ? 42 : 100
    readonly property real galleryHeight: Math.min(rowHeight * (category === 2 ? 8 : 3), Math.max(rowHeight, availableHeight))
    readonly property var catalog: access.catalog
    readonly property var sections: ["Screenshots", "Videos", "Themes", "Wallpapers"]
    property int category: 0
    property var selection: null
    // A refresh can insert a newer capture ahead of the one being viewed.
    readonly property int position: {
        if (!selection || !entries.length) return -1
        if (entries[selection.index]?.value === selection.value) return selection.index
        const index = entries.findIndex(item => item.value === selection.value)
        return index >= 0 ? index : Math.min(selection.index, entries.length - 1)
    }
    property Page page: menu
    readonly property int section: page === menu ? -1 : category
    readonly property var entries: catalog?.[sections[category].toLowerCase()] ?? []
    readonly property var theme: catalog?.themes.find(item => item.value === catalog.theme)
    readonly property var capture: page === detail && category < 2 ? (detail.item as QuickViewer)?.entry : null
    property int fadeMs: 0
    tones: access.tones
    backDuration: Style.dismissMs
    contentHeight: page.implicitHeight + (warning.visible ? warning.implicitHeight + 8 : 0)

    function select(index) {
        selection = entries[index] ? {index, value: entries[index].value} : null
    }

    function visit(target, pointer, forward) {
        // A reversal follows the same path back from the currently painted frame.
        if (page.opacity === 1) page.fromRight = !forward
        if (!target.opacity) target.fromRight = forward
        fadeMs = navigate(pointer, forward)
        page = target
        if (!pointer || target === detail) (target.item as Item)?.forceActiveFocus()
    }

    function back(pointer) {
        if (page === detail && category !== 3) {
            visit(collection, pointer, false)
            const grid = collection.item as GridView
            if (grid) {
                grid.currentIndex = position
                grid.positionViewAtIndex(position, GridView.Contain)
            }
        } else {
            visit(menu, pointer, false)
            if (catalog) access.error = ""
            if (!pointer) (menu.item as Menu).focusRow(category)
        }
    }
    function handleEscape() {
        if (page === menu) return false
        back(false)
        return true
    }
    Keys.onPressed: event => {
        if (event.key !== Qt.Key_C || event.modifiers !== Qt.ControlModifier) return
        const entry = page === collection && category < 2 ? entries[(collection.item as GridView)?.currentIndex] : capture
        if (!entry) return
        event.accepted = true
        access.copy(entry)
    }

    // Keep both sides of the handoff painted. Only the destination accepts
    // input. The gallery remains mounted behind a viewer for exact scroll return.
    component Page: Loader {
        id: view
        property bool fromRight: true
        property bool keep: false
        readonly property bool selected: root.page === this
        width: root.width
        enabled: selected
        active: keep || selected || opacity > 0
        visible: opacity > 0
        opacity: selected ? 1 : 0
        transform: Translate { x: root.slideOffset(view.opacity, view.fromRight) }
        Behavior on opacity {
            enabled: root.fadeMs > 0
            NumberAnimation {
                duration: root.fadeMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
    }

    readonly property Component panelHeader: Component {
        Item {
            PanelTitle {
                tones: root.tones
                width: parent.width
                text: root.access.title
                opacity: Math.max(0, 2 * menu.opacity - 1)
            }
            PanelBackButton {
                id: arrow
                enabled: root.section >= 0
                opacity: 1 - menu.opacity
                visible: opacity > 0
                tones: root.tones
                onActivated: byPointer => root.back(byPointer)
            }
            PanelTitle {
                tones: root.tones
                x: arrow.titleX
                opacity: Math.max(0, 1 - 2 * menu.opacity)
                width: (folder.visible ? folder.x : parent.width) - x
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 13
                text: root.sections[root.category]
            }
            PanelIconButton {
                id: folder
                anchors.right: parent.right
                anchors.rightMargin: -10
                enabled: !!root.capture
                opacity: root.category < 2 ? detail.opacity : 0
                visible: opacity > 0 && (enabled || !detail.selected)
                tones: root.tones
                label: "Go to folder"
                icon: "󰉖"; fallback: "📂"
                onActivated: {
                    const path = root.capture.value
                    if (!Qt.openUrlExternally(StatePath.fileUrl(path.slice(0, path.lastIndexOf("/") + 1))))
                        root.access.error = "Could not open folder"
                }
                PanelHint { tones: root.tones; label: folder.label; requested: folder.hovered }
            }
        }
    }
    Page {
        id: menu
        keep: true
        sourceComponent: home
    }
    Page {
        id: collection
        keep: root.page === detail && root.category !== 3
        sourceComponent: root.entries.length ? gallery : empty
    }
    Page {
        id: detail
        sourceComponent: root.entries.length ? viewer : empty
    }
    Caption {
        id: warning
        y: root.page.implicitHeight + 8
        visible: !!root.access.error
        text: root.access.error
        width: parent.width
        wrapMode: Text.Wrap
    }
    component Caption: Text {
        font.family: root.tones.family
        font.pixelSize: 13
        textFormat: Text.PlainText
        color: root.tones.muted
    }
    component Divider: Item {
        width: parent.width; height: 20
        Rectangle { width: parent.width; height: 1; y: 9; color: root.tones.line }
    }
    component Swatches: Row {
        required property var colors
        spacing: 3
        Repeater {
            model: parent.colors ?? []
            Rectangle {
                required property string modelData
                width: 10; height: 10; radius: 5
                color: modelData
            }
        }
    }
    Component {
        id: home
        Menu {}
    }
    component Menu: Column {
        function focusRow(index) { (rows.itemAt(index) as MenuRow)?.button.forceActiveFocus() }
        RadioToggle {
            tones: root.tones
            label: "Keep awake"
            iconColor: checked ? root.access.spec.popup?.accent ?? root.access.tint : tones.muted
            icon: "󰅶"; fallback: "☕"
            checked: root.access.active
            busy: false
            onToggled: root.access.trigger()
        }
        Divider {}
        Repeater {
            id: rows
            model: root.sections
            delegate: MenuRow {}
        }
    }
    component MenuRow: Column {
        id: row
        required property int index
        required property string modelData
        readonly property alias button: action
        readonly property var sample: index === 0 ? root.catalog?.screenshots[0]
            : index === 1 ? root.catalog?.videos[0] : index === 3 ? root.catalog?.wallpapers[root.catalog.wallpaper] : null
        width: parent.width
        Divider { visible: row.index === 2 }
        PanelButton {
            id: action
            width: parent.width; height: 46
            tones: root.tones
            label: ["Screenshots", "Videos", "Theme", "Wallpaper"][row.index]
            labelOpacity: 0
            onActivated: byPointer => {
                root.category = row.index
                root.selection = null
                root.visit(row.index === 3 ? detail : collection, byPointer, true)
            }
            Glyph {
                x: Style.rowInset
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                icon: ["󰹑", "󰕧", "󰏘", "󰸉"][row.index]
                fallback: ["▣", "▶", "◉", "▧"][row.index]
                tint: root.tones.muted
            }
            Caption {
                id: caption
                x: Style.rowLabelX
                anchors.verticalCenter: parent.verticalCenter
                text: action.label
                font.pixelSize: action.width < 240 ? 12 : 14
                color: root.tones.ink
            }
            Row {
                id: tail
                readonly property real room: action.width - caption.x - caption.width - Style.rowInset
                    - arrow.width - 2 * spacing
                anchors.right: parent.right
                anchors.rightMargin: Style.rowInset
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Caption {
                    id: summary
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    text: row.index === 0 && root.catalog ? String(root.catalog.screenshots.length)
                        : row.index === 1 && root.catalog ? String(root.catalog.videos.length)
                        : row.index === 2 ? root.theme?.label ?? "" : ""
                    width: Math.min(implicitWidth, Math.max(0, tail.room - (swatches.width ? swatches.width + tail.spacing : 0)))
                    elide: Text.ElideMiddle
                    maximumLineCount: 1
                }
                Swatches {
                    id: swatches
                    anchors.verticalCenter: parent.verticalCenter
                    colors: row.index === 2 ? root.theme?.colors : []
                }
                QuickPreview {
                    id: preview
                    visible: width > 0
                    anchors.verticalCenter: parent.verticalCenter
                    width: row.sample && tail.room >= summary.width + tail.spacing + 50 ? 50 : 0
                    height: 29
                    entry: visible ? row.sample : null
                    fullSize: row.index === 0 || row.index === 3
                    showDuration: false
                    tones: root.tones
                }
                Glyph {
                    id: arrow
                    anchors.verticalCenter: parent.verticalCenter
                    family: root.tones.family
                    icon: "󰅂"; fallback: "›"; size: 16
                    tint: root.tones.muted
                }
            }
        }
    }
    Component {
        id: empty
        Item {
            implicitHeight: root.access.loading ? root.galleryHeight : Math.min(100, root.galleryHeight)
            Caption {
                anchors.centerIn: parent
                text: root.access.loading ? "Loading…" : ["No screenshots", "No videos", "No Omarchy themes", "No wallpapers"][root.category]
            }
        }
    }
    Component {
        id: gallery
        GridView {
            id: grid
            readonly property bool themes: root.category === 2
            implicitHeight: Math.min(Math.ceil(count / (themes ? 1 : 2)) * cellHeight, root.galleryHeight)
            cellWidth: width / (themes ? 1 : 2)
            cellHeight: root.rowHeight
            clip: true
            cacheBuffer: 0
            boundsBehavior: Flickable.StopAtBounds
            activeFocusOnTab: true
            highlightMoveDuration: 0
            model: root.entries
            PanelScroll on contentY { id: scroll; widget: root.access }
            ListHover { id: hover; scrollBehavior: scroll }
            onActiveFocusChanged: if (activeFocus) hover.keyboardNavigation = true
            onCurrentIndexChanged: if (activeFocus) hover.keyboardNavigation = true
            delegate: PanelButton {
                id: tile
                required property int index
                required property var modelData
                width: grid.cellWidth; height: grid.cellHeight
                label: modelData.label
                labelOpacity: 0
                tones: root.tones
                hoverEnabled: hover.hoverEnabled
                activeFocusOnTab: false
                TapHandler {
                    enabled: !grid.themes
                    acceptedButtons: Qt.RightButton
                    onTapped: root.access.copy(tile.modelData, true)
                }
                onActivated: byPointer => {
                    if (grid.themes) root.access.apply(true, modelData.value)
                    else {
                        grid.currentIndex = index
                        root.select(index)
                        root.visit(detail, byPointer, true)
                    }
                }
                Loader {
                    anchors.fill: parent
                    anchors.margins: 4
                    sourceComponent: tile.modelData.colors ? themeRow : imageTile
                    Component {
                        id: imageTile
                        QuickPreview {
                            tones: root.tones
                            entry: tile.modelData
                            fullSize: !tile.modelData.video
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                opacity: root.access.copied === tile.modelData.value ? 1 : 0
                                visible: opacity > 0
                                HoverFade on opacity {
                                    enabled: root.tones.motionEnabled && root.access.animateCopy
                                    duration: Style.confirmationMs
                                }
                                height: 26
                                radius: 6
                                color: Qt.alpha(root.tones.paper, 0.94)
                                Caption {
                                    anchors.centerIn: parent
                                    text: "✓ Copied"
                                    color: root.tones.accent
                                }
                            }
                        }
                    }
                    Component {
                        id: themeRow
                        Item {
                            Swatches {
                                anchors.verticalCenter: parent.verticalCenter
                                x: 4
                                colors: tile.modelData.colors
                            }
                            Caption {
                                id: themeName
                                x: 63
                                width: parent.width - x - 26
                                anchors.verticalCenter: parent.verticalCenter
                                text: tile.label
                                maximumLineCount: 1
                                elide: Text.ElideMiddle
                                color: root.tones.ink
                                PanelHint { tones: root.tones; label: themeName.text; requested: tile.hovered && themeName.truncated }
                            }
                            Glyph {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                family: root.tones.family
                                icon: "󰄬"; fallback: "✓"
                                tint: root.tones.accent
                                opacity: root.catalog.theme === tile.modelData.value ? 1 - wait.opacity : 0
                            }
                            Spinner {
                                id: wait
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                tones: root.tones
                                active: root.access.pending === tile.modelData.value && root.catalog.theme !== tile.modelData.value
                            }
                        }
                    }
                }
            }
        }
    }
    Component {
        id: viewer
        QuickViewer {
            access: root.access
            availableHeight: root.availableHeight
            entries: root.entries
            wallpapers: root.category === 3
            position: Math.min(root.entries.length - 1, root.position >= 0 ? root.position : root.catalog?.wallpaper ?? 0)
            onSeek: index => root.select(index)
        }
    }
}

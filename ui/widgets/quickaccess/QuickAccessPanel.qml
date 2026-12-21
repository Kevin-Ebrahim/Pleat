pragma ComponentBehavior: Bound
import QtQuick
import "../.."

NavigablePanel {
    id: root
    required property var access
    readonly property var catalog: access.catalog
    readonly property var sections: ["Screenshots", "Videos", "Themes", "Wallpapers"]
    property int section: -1
    property int position: -1
    readonly property bool viewing: section === 3 || position >= 0
    readonly property var entries: section < 0 ? [] : catalog?.[sections[section].toLowerCase()] ?? []
    readonly property var theme: catalog?.themes.find(item => item.value === catalog.theme)
    tones: access.tones
    contentHeight: body.implicitHeight

    function visit(target, index, pointer) {
        navigate(pointer, target > section || index >= 0)
        section = target
        position = index
        if (!pointer) (view.item as Item)?.forceActiveFocus()
    }
    function back(pointer) {
        const previous = position
        const parentSection = section
        if (viewing && section !== 3) {
            visit(section, -1, pointer)
            const grid = view.item as GridView
            if (!grid) return
            grid.currentIndex = previous
            grid.positionViewAtIndex(previous, GridView.Contain)
        } else {
            visit(-1, -1, pointer)
            const menu = view.item as Menu
            if (!pointer) menu.focusRow(parentSection)
        }
    }
    function handleEscape() {
        if (section < 0) return false
        back(false)
        return true
    }
    readonly property Component panelHeader: Component {
        Item {
            PanelBackButton {
                id: arrow
                visible: root.section >= 0
                tones: root.tones
                onActivated: root.back(pointerActivation)
            }
            PanelTitle {
                tones: root.tones
                x: arrow.visible ? arrow.titleX : 0
                width: parent.width - x
                text: root.sections[root.section] ?? root.access.title
            }
        }
    }
    Column {
        id: body
        width: parent.width
        opacity: root.progress
        x: root.slide
        spacing: 8
        Loader {
            id: view
            width: parent.width
            sourceComponent: root.section < 0 ? home : !root.entries.length ? empty
                : root.viewing ? viewer : gallery
        }
        Caption {
            visible: !!root.access.error
            text: root.access.error
            width: parent.width
            wrapMode: Text.Wrap
        }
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
            onActivated: root.visit(row.index, -1, pointerActivation)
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
                anchors.right: parent.right
                anchors.rightMargin: Style.rowInset
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Caption {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 12
                    text: row.index === 0 && root.catalog ? String(root.catalog.screenshots.length)
                        : row.index === 2 ? root.theme?.label ?? "" : ""
                    width: Math.min(implicitWidth, Math.max(0, action.width - caption.x - caption.width - 54 - preview.width - swatches.width))
                    elide: Text.ElideRight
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
                    width: row.sample && action.width >= 230 ? 50 : 0; height: 29
                    entry: visible ? row.sample : null
                    tones: root.tones
                }
                Glyph {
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
        Caption {
            text: root.access.loading ? "Loading…" : ["No screenshots", "No videos", "No Omarchy themes", "No wallpapers"][root.section]
        }
    }
    Component {
        id: gallery
        GridView {
            id: grid
            readonly property bool themes: root.section === 2
            implicitHeight: Math.min(Math.ceil(count / (themes ? 1 : 2)) * cellHeight, themes ? 336 : 300)
            cellWidth: width / (themes ? 1 : 2)
            cellHeight: themes ? 42 : 100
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
                onActivated: {
                    if (grid.themes) root.access.apply(true, modelData.value)
                    else root.visit(root.section, index, pointerActivation)
                }
                Loader {
                    anchors.fill: parent
                    anchors.margins: 4
                    sourceComponent: grid.themes ? themeRow : imageTile
                    Component {
                        id: imageTile
                        QuickPreview {
                            tones: root.tones
                            entry: tile.modelData
                            PanelHint { tones: root.tones; label: tile.label; requested: tile.hovered }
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
                                x: 63
                                width: parent.width - x - 26
                                anchors.verticalCenter: parent.verticalCenter
                                text: tile.label
                                elide: Text.ElideRight
                                color: root.tones.ink
                            }
                            Glyph {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                family: root.tones.family
                                icon: "󰄬"; fallback: "✓"
                                tint: root.tones.accent
                                visible: root.catalog.theme === tile.modelData.value && !wait.active
                            }
                            Spinner {
                                id: wait
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                tones: root.tones
                                active: root.access.pending === tile.modelData.value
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
            entries: root.entries
            wallpapers: root.section === 3
            position: Math.min(root.entries.length - 1, root.position >= 0 ? root.position : root.catalog?.wallpaper ?? 0)
            onSeek: index => root.position = index
        }
    }
}

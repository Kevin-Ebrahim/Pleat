pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import "../.."
import "TrayText.js" as TrayText

Column {
    id: root
    required property TrayState tray
    required property SystemTrayItem entry
    readonly property var tones: tray.tones
    required property real limit
    required property bool hintsEnabled
    readonly property real backOffset: previous.x
    property var path: []
    readonly property bool canPin: !path.length && !!entry && !!tray.key(entry)
    readonly property real minimumHeight: heading.height + (canPin ? pin.height : 0)
    property real measuredHeight: 0
    onPathChanged: {
        measuredHeight = 0
        Qt.callLater(measure)
    }
    onEntryChanged: Qt.callLater(measure)

    function measure() {
        const level = levels.itemAt(path.length) as Column
        if (entry?.hasMenu && (!level || level.height <= level.topPadding)) return
        measuredHeight = minimumHeight + (level?.height ?? 0)
    }

    signal back(bool pointer)
    signal forward(bool pointer)

    function reset() { path = [] }
    function pop() {
        if (!path.length) return false
        path = path.slice(0, -1)
        return true
    }

    Item {
        id: heading
        width: root.width; height: 36
        PanelBackButton {
            id: previous
            tones: root.tones
            onActivated: root.back(pointerActivation)
        }
        PanelTitle {
            id: title
            x: previous.titleX
            width: parent.width - x
            tones: root.tones
            text: root.path.length ? TrayText.line(root.path[root.path.length - 1]?.text) || "Submenu"
                : TrayText.title(root.entry) || "Unknown app"
            elide: Text.ElideMiddle
            HoverHandler { id: titleHover }
            PanelHint {
                tones: root.tones
                requested: root.hintsEnabled && titleHover.hovered && title.truncated
                label: title.text
            }
        }
    }
    PanelButton {
        id: pin
        visible: root.canPin
        tones: root.tones
        width: root.width
        secondary: true
        label: root.entry && root.tray.isPinned(root.entry) ? "Unpin from bar" : "Pin to bar"
        onActivated: {
            root.tray.togglePin(root.entry)
            root.back(pointerActivation)
        }
    }

    // Keep each parent open while its submenu is in use. Closing it can
    // invalidate the child handle on the bus.
    Repeater {
        id: levels
        model: root.entry?.hasMenu ? root.path.length + 1 : 0
        delegate: Column {
            id: level
            required property int index
            width: root.width
            visible: index === root.path.length
            topPadding: 6
            onHeightChanged: if (index === root.path.length) Qt.callLater(root.measure)
            QsMenuOpener {
                id: opener
                menu: level.index === 0 ? root.entry?.menu ?? null : root.path[level.index - 1] ?? null
            }
            ListView {
                id: actions
                width: level.width
                height: Math.min(contentHeight, Math.max(34,
                    root.limit - root.minimumHeight - level.topPadding))
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                PanelScroll on contentY { id: motion; widget: root.tray }
                ListHover { id: hover; scrollBehavior: motion }
                model: opener.children
                keyNavigationEnabled: false
                Keys.onPressed: event => {
                    const key = event.key
                    if (![Qt.Key_Up, Qt.Key_Down, Qt.Key_Home, Qt.Key_End].includes(key)) return
                    event.accepted = true
                    const step = key === Qt.Key_Up || key === Qt.Key_End ? -1 : 1
                    const start = key === Qt.Key_Home ? 0 : key === Qt.Key_End ? count - 1 : currentIndex + step
                    const previousIndex = currentIndex
                    for (let i = start; i >= 0 && i < count; i += step) {
                        currentIndex = i
                        if (currentItem?.enabled) {
                            currentItem.forceActiveFocus()
                            return
                        }
                    }
                    currentIndex = previousIndex
                    currentItem?.forceActiveFocus()
                }
                delegate: FocusScope {
                    id: row
                    required property QsMenuEntry modelData
                    required property int index
                    readonly property string text: TrayText.line(modelData?.text)
                    // The app can drop its menu entries before the model removes their rows.
                    readonly property bool separator: modelData?.isSeparator ?? false
                    enabled: !separator && !!modelData?.enabled && (!!text || icon.available)
                    visible: !!modelData
                    width: level.width; height: separator ? 9 : 34
                    Rectangle {
                        visible: row.separator
                        width: parent.width; height: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: root.tones.line
                    }
                    PanelButton {
                        id: option
                        anchors.fill: parent
                        visible: !row.separator
                        focus: true
                        label: row.text || (icon.available ? "App action" : "Unavailable action")
                        hoverEnabled: hover.hoverEnabled
                        onActiveFocusChanged: if (activeFocus) {
                            hover.keyboardNavigation = true
                            actions.currentIndex = row.index
                            actions.positionViewAtIndex(row.index, ListView.Contain)
                        }
                        labelOpacity: 0
                        tones: root.tones
                        onActivated: {
                            if (row.modelData.hasChildren) {
                                root.forward(pointerActivation)
                                root.path = [...root.path, row.modelData]
                            } else {
                                row.modelData.triggered()
                                root.tray.dismissRequested(pointerActivation)
                            }
                        }
                        TrayIcon {
                            id: icon
                            visible: row.modelData?.buttonType === QsMenuButtonType.None
                            source: visible && row.modelData ? row.modelData.icon : ""
                            x: Style.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16
                        }
                        Text {
                            x: Style.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.modelData?.checkState !== Qt.Checked ? ""
                                : row.modelData?.buttonType === QsMenuButtonType.RadioButton ? "●" : "✓"
                            color: root.tones.accent
                        }
                        Text {
                            id: caption
                            x: Style.rowLabelX
                            width: parent.width - x - 24
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.text || (icon.available ? "" : option.label)
                            textFormat: Text.PlainText
                            elide: Text.ElideMiddle
                            maximumLineCount: 1
                            font.family: root.tones.family
                            font.pixelSize: 13
                            color: root.tones.ink
                        }
                        Glyph {
                            visible: row.modelData?.hasChildren ?? false
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "󰅂"
                            fallback: "›"
                            tint: root.tones.muted
                        }
                    }
                    HoverHandler { id: rowHover }
                    PanelHint {
                        tones: root.tones
                        requested: root.hintsEnabled && hover.hoverEnabled && rowHover.hovered && caption.truncated
                        label: option.label
                    }
                }
            }
        }
    }
}

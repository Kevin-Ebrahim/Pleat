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
    property var path: []
    readonly property bool canPin: !path.length && !!entry && !!tray.key(entry)
    readonly property real minimumHeight: heading.height
    property real measuredHeight: 0
    onPathChanged: {
        measuredHeight = 0
        Qt.callLater(measure)
    }
    onEntryChanged: Qt.callLater(measure)

    function measure() {
        const level = levels.itemAt(path.length) as Column
        if (entry?.hasMenu && (!level || !level.height)) return
        measuredHeight = minimumHeight + (level?.height ?? 0)
    }

    signal back(bool pointer)
    signal forward(bool pointer)
    signal invoked(bool pointer)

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
            x: 0
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            onActivated: root.back(pointerActivation)
        }
        PanelTitle {
            id: title
            x: previous.titleX
            width: Math.max(0, (pin.visible ? pin.x - 5 : parent.width) - x)
            tones: root.tones
            text: root.path.length ? TrayText.line(root.path[root.path.length - 1]?.text) || "Submenu"
                : TrayText.title(root.entry) || "Unknown app"
            elide: Text.ElideMiddle
            HoverHandler {
                id: titleHover
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            }
            PanelHint {
                tones: root.tones
                requested: root.hintsEnabled && titleHover.hovered && title.truncated
                label: title.text
            }
        }
        PanelIconButton {
            id: pin
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.canPin
            tones: root.tones
            accented: root.tray.isPinned(root.entry)
            Accessible.checkable: true
            Accessible.checked: accented
            label: accented ? "Unpin from bar" : "Pin to bar"
            icon: accented ? "󰐃" : "󰤱"
            fallback: accented ? "✓" : "+"
            iconRotation: 36
            onActivated: root.tray.togglePin(root.entry)
            PanelHint {
                tones: root.tones
                requested: root.hintsEnabled && pin.hovered && !pin.pressed
                label: pin.label
            }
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
            topPadding: actions.count ? 6 : 0
            Connections {
                target: opener.menu
                function onMenuChanged() {
                    if (level.visible && !opener.children.values.length) root.measuredHeight = root.minimumHeight
                }
            }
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
                    enabled: !separator && !!modelData?.enabled && (!!text || artwork.available)
                    visible: !!modelData
                    width: level.width
                    property int buttonType: QsMenuButtonType.None
                    Component.onCompleted: {
                        // A partial state update can omit the original toggle type.
                        buttonType = modelData.buttonType
                        // Live label updates must not move the actions below this one.
                        height = separator ? 9 : Math.max(34, caption.implicitHeight + 12)
                    }
                    Rectangle {
                        visible: row.separator
                        width: parent.width; height: 1
                        anchors.verticalCenter: parent.verticalCenter
                        color: Qt.alpha(root.tones.ink, 0.1)
                    }
                    PanelButton {
                        id: option
                        anchors.fill: parent
                        visible: !row.separator
                        focus: true
                        label: row.text || (artwork.available ? "App action" : "Unavailable action")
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
                                root.invoked(pointerActivation)
                                row.modelData.triggered()
                            }
                        }
                        TrayIcon {
                            id: artwork
                            source: row.modelData ? row.modelData.icon : ""
                            x: Style.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16
                        }
                        Text {
                            id: caption
                            x: row.modelData?.icon ? Style.rowLabelX : Style.rowInset
                            width: Math.max(0, row.width - x - Style.rowInset - indicators.space)
                            height: row.height ? Math.max(0, row.height - 12) : implicitHeight
                            verticalAlignment: Text.AlignVCenter
                            anchors.verticalCenter: parent.verticalCenter
                            text: row.text || (artwork.available ? "" : option.label)
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            maximumLineCount: 2
                            font.family: root.tones.family
                            font.pixelSize: 13
                            color: root.tones.ink
                        }
                        Row {
                            id: indicators
                            // A pinned menu can be measured while its parent is invisible.
                            readonly property bool checkable: row.buttonType !== QsMenuButtonType.None
                            readonly property int space: (checkable ? check.width : 0)
                                + (arrow.shown ? arrow.width : 0) + (checkable || arrow.shown ? Style.rowInset : 0)
                            anchors.right: parent.right
                            anchors.rightMargin: Style.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            Glyph {
                                id: check
                                visible: row.modelData?.checkState === Qt.Checked
                                readonly property bool radio: row.buttonType === QsMenuButtonType.RadioButton
                                icon: radio ? "●" : "󰄬"
                                fallback: radio ? "●" : "✓"
                                family: root.tones.family
                                size: 16
                                tint: root.tones.accent
                            }
                            Glyph {
                                id: arrow
                                readonly property bool submenu: row.modelData?.hasChildren ?? false
                                readonly property bool shown: submenu || (!artwork.available && !indicators.checkable
                                    && /^(quit|exit)$/i.test(row.text))
                                visible: shown
                                icon: submenu ? "󰅂" : "󰍃"
                                fallback: submenu ? "›" : "⇥"
                                family: root.tones.family
                                size: 16
                                tint: root.tones.muted
                            }
                        }
                    }
                    HoverHandler {
                        id: rowHover
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    }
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

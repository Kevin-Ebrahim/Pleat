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
    required property real viewportHeight
    required property bool showHeading
    required property real actionsOpacity
    required property bool hintsEnabled
    property var path: []
    readonly property bool canPin: !path.length && !!entry && !!tray.key(entry)
    readonly property real minimumHeight: heading.height
    readonly property int iconSize: 16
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
    signal invoked()
    signal moveFocus(int key, var fromEntry)

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Left) back(false)
        else if ([Qt.Key_Down, Qt.Key_Up, Qt.Key_Home, Qt.Key_End].includes(event.key)) moveFocus(event.key, null)
        else return
        event.accepted = true
    }

    function reset() { path = [] }
    function pop(pointer) {
        if (!path.length) return false
        const parentEntry = path[path.length - 1]
        path = path.slice(0, -1)
        forceActiveFocus()
        if (!pointer) moveFocus(Qt.Key_Left, parentEntry)
        return true
    }

    Item {
        id: heading
        opacity: root.showHeading ? 1 : 0
        width: root.width; height: 36
        PanelBackButton {
            id: previous
            x: 0
            hoverEnabled: root.hintsEnabled
            anchors.verticalCenter: parent.verticalCenter
            tones: root.tones
            onActivated: byPointer => root.back(byPointer)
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
        TrayPin {
            id: pin
            tray: root.tray
            entry: root.entry
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: root.canPin
            hoverEnabled: root.hintsEnabled
        }
    }

    // Keep each parent open while its submenu is in use. Closing it can
    // invalidate the child handle on the bus.
    Repeater {
        id: levels
        model: root.entry?.hasMenu ? root.path.length + 1 : 0
        delegate: Column {
            id: level
            opacity: root.actionsOpacity
            required property int index
            width: root.width
            visible: index === root.path.length
            topPadding: actions.count ? 6 : 0
            Connections {
                target: opener.menu
                function onMenuChanged() {
                    if (level.index === root.path.length && !opener.children.values.length) root.measuredHeight = root.minimumHeight
                }
            }
            Connections {
                target: root
                enabled: level.index === root.path.length
                function onMoveFocus(key, fromEntry) { actions.seek(key, fromEntry) }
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
                function seek(key, fromEntry) {
                    const step = key === Qt.Key_Up || key === Qt.Key_End ? -1 : 1
                    let start = currentIndex + step
                    if (fromEntry) start = opener.children.values.indexOf(fromEntry)
                    else if (!activeFocus || key === Qt.Key_Home || key === Qt.Key_End) start = step > 0 ? 0 : count - 1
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
                    // Keep the text clear of the moving bottom edge. Scrolling still clips normally.
                    readonly property real rowBottom: level.y + actions.y + y - actions.contentY + height
                    opacity: root.viewportHeight >= root.height ? 1
                        : Math.max(0, Math.min(1, (root.viewportHeight - rowBottom + 6) / 6))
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
                        Accessible.checkable: indicators.checkable
                        Accessible.checked: row.modelData?.checkState === Qt.Checked
                        Accessible.role: check.radio ? Accessible.RadioButton
                            : indicators.checkable ? Accessible.CheckBox : Accessible.Button
                        Keys.onRightPressed: event => {
                            event.accepted = !!row.modelData?.hasChildren
                            if (event.accepted) option.activated(false)
                        }
                        hoverEnabled: hover.hoverEnabled
                        onActiveFocusChanged: if (activeFocus) {
                            hover.keyboardNavigation = true
                            actions.currentIndex = row.index
                            actions.positionViewAtIndex(row.index, ListView.Contain)
                        }
                        labelOpacity: 0
                        tones: root.tones
                        onActivated: byPointer => {
                            if (row.modelData.hasChildren) {
                                root.forceActiveFocus()
                                root.forward(byPointer)
                                root.path = [...root.path, row.modelData]
                            } else {
                                root.invoked()
                                row.modelData.triggered()
                            }
                        }
                        TrayIcon {
                            id: artwork
                            source: row.modelData ? row.modelData.icon : ""
                            x: Style.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.iconSize; height: width
                        }
                        Text {
                            id: caption
                            x: row.text && row.modelData?.icon ? Style.rowLabelX : Style.rowInset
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
                            Rectangle {
                                visible: indicators.checkable && !option.Accessible.checked
                                width: check.width
                                height: width
                                color: "transparent"
                                radius: check.radio ? width / 2 : 4
                                border.color: root.tones.muted
                                opacity: 0.55
                            }
                            Glyph {
                                id: check
                                visible: option.Accessible.checked
                                readonly property bool radio: row.buttonType === QsMenuButtonType.RadioButton
                                icon: radio ? "●" : "󰄬"
                                fallback: radio ? "●" : "✓"
                                family: root.tones.family
                                size: root.iconSize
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
                                size: root.iconSize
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
                        requested: !row.separator && !!row.text && caption.truncated
                            && root.hintsEnabled && hover.hoverEnabled && rowHover.hovered
                        label: row.text
                    }
                }
            }
        }
    }
}

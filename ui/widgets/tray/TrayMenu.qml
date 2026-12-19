pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import "../.."

Column {
    id: root
    required property TrayState tray
    required property SystemTrayItem entry
    readonly property var tones: tray.tones
    property var path: []
    signal back(bool pointer)
    signal forward(bool pointer)

    function reset() { path = [] }
    function pop() {
        if (!path.length) return false
        path = path.slice(0, -1)
        return true
    }

    Item {
        width: root.width; height: 36
        PanelBackButton {
            id: previous
            tones: root.tones
            onActivated: root.back(pointerActivation)
        }
        PanelTitle {
            x: previous.titleX
            width: parent.width - x
            tones: root.tones
            text: root.path[root.path.length - 1]?.text ?? (root.entry?.title || root.entry?.id || "")
        }
    }
    PanelButton {
        visible: !root.path.length && !!root.entry && !!root.tray.key(root.entry)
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
        model: root.entry?.hasMenu ? root.path.length + 1 : 0
        delegate: Column {
            id: level
            required property int index
            width: root.width
            visible: index === root.path.length
            topPadding: 6
            QsMenuOpener {
                id: opener
                menu: level.index === 0 ? root.entry?.menu ?? null : root.path[level.index - 1] ?? null
            }
            Repeater {
                model: opener.children
                delegate: Item {
                    id: row
                    required property QsMenuEntry modelData
                    // The app can drop its menu entries before the model removes their rows.
                    readonly property bool separator: modelData?.isSeparator ?? false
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
                        enabled: row.modelData?.enabled ?? false
                        label: row.modelData?.text ?? ""
                        labelOpacity: 0
                        tones: root.tones
                        onActivated: {
                            if (row.modelData.hasChildren) {
                                root.forward(pointerActivation)
                                root.path = [...root.path, row.modelData]
                            } else {
                                row.modelData.triggered()
                                root.tray.dismissRequested()
                            }
                        }
                        Image {
                            visible: row.modelData?.buttonType === QsMenuButtonType.None
                            source: row.modelData ? row.modelData.icon : ""
                            x: Style.rowInset
                            anchors.verticalCenter: parent.verticalCenter
                            width: 16; height: 16
                            sourceSize: Qt.size(16, 16)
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
                            text: option.label
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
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
                        PanelHint {
                            tones: root.tones
                            requested: option.hovered && caption.truncated
                            label: option.label
                        }
                    }
                }
            }
        }
    }
}

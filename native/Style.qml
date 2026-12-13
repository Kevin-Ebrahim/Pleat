pragma Singleton
import QtQuick
import Quickshell

QtObject {
    readonly property var config: JSON.parse(Quickshell.env("PLEAT_CONFIG"))
    readonly property string family: config.theme.font
    readonly property color paper: config.theme.paper
    readonly property color ink: config.theme.ink
    readonly property color muted: config.theme.muted
    readonly property color line: config.theme.line
    readonly property color accent: config.theme.accent
    readonly property bool reduced: config.reduced
    readonly property int diameter: 36
    readonly property int edge: 14
    readonly property int top: 10
}

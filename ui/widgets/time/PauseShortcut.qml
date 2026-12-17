import QtQuick
import "../.."

ActivityShortcut {
    required property bool running
    required property string subject
    label: (running ? "Pause " : "Resume ") + subject
    icon: running ? "󰏤" : "󰐊"
    fallback: running ? "Ⅱ" : "▶"
}

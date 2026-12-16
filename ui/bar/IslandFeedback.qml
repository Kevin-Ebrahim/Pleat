pragma ComponentBehavior: Bound
import QtQuick
import ".."

IslandReveal {
    id: root
    required property var clock
    readonly property var dynamic: clock.dynamic
    readonly property alias completion: notice
    readonly property alias meter: reading
    x: -clock.padding
    width: clock.width + 2 * clock.padding
    height: clock.height
    required property real extension
    required property real clockWidth
    required property string family
    required property color ink
    property WidgetState provider: null
    animate: !!provider?.tones.motionEnabled
    property int level: 0
    property bool muted: false
    showing: expiry.running && accepts(provider)

    function accepts(widget) {
        return !!widget?.available && !!dynamic?.feedback?.includes(widget.spec.id)
            && clock.meterRoom >= extension
    }

    function show(widget, percent, silent) {
        if (!accepts(widget)) {
            // A newer adjustment supersedes the old reading even when Omarchy shows it.
            expiry.stop()
            return false
        }
        provider = widget
        level = percent
        muted = silent
        expiry.restart()
        return true
    }
    onDynamicChanged: if (!dynamic?.feedback?.includes(provider?.spec.id)) expiry.stop()
    Timer { id: expiry; interval: root.dynamic?.feedback_ms ?? 1500 }

    // Independent lifetimes let the user adjust volume while reading a completion.
    IslandCompletion {
        id: notice
        clock: root.clock
        width: root.width
        y: root.height + (clock.host.joined ? clock.host.height : 0)
    }
    Item {
        id: reading
        anchors.fill: parent
        opacity: Math.max(0, Math.min(root.fade, (width - root.clockWidth - 144) / 24))
        visible: opacity > 0
        Row {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                choices: root.provider?.iconChoices ?? []
                fallback: root.provider?.fallback ?? ""
                family: root.provider?.spec.font ?? root.family
                size: 16
                tint: root.provider?.spec.active_color ?? Style.accent
            }
            Text {
                text: root.muted ? "Muted" : root.level + "%"
                font.family: root.family
                font.pixelSize: 12
                color: root.ink
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 16
            width: Math.min(64, Math.max(0, (root.width - root.clockWidth) / 2 - anchors.rightMargin - 10))
            height: 5
            radius: height / 2
            color: Qt.alpha(root.ink, 0.2)
            Rectangle {
                width: root.muted ? 0 : parent.width * Math.min(1, root.level / 100)
                height: parent.height
                radius: parent.radius
                color: root.provider?.spec.active_color ?? Style.accent
            }
        }
    }
}

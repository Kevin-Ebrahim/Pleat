pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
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
    property int level: 0
    property bool muted: false
    readonly property bool showing: expiry.running && !!provider?.available
        && !!dynamic?.feedback?.includes(provider.spec.id) && dynamic.room >= extension
    property real progress: showing ? 1 : 0
    Behavior on progress {
        enabled: !Style.reduced && !!root.provider?.tones.motionEnabled
        NumberAnimation {
            duration: root.showing ? Style.navigationMs : Style.dismissMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }

    function show(widget, percent, silent) {
        if (!dynamic?.feedback?.includes(widget.spec.id)) return
        provider = widget
        level = percent
        muted = silent
        expiry.restart()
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
        opacity: Math.max(0, Math.min(1, root.progress * 2 - 1, (width - root.clockWidth - 144) / 24))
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

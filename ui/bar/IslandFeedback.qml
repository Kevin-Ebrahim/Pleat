pragma ComponentBehavior: Bound
import QtQuick
import ".."

Item {
    id: root
    required property var dynamic
    required property real extension
    required property real reveal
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
        enabled: !Style.reduced
        NumberAnimation {
            duration: 240
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
        }
    }

    function show(widget, percent, silent) {
        provider = widget
        level = percent
        muted = silent
        expiry.restart()
    }
    Timer { id: expiry; interval: root.dynamic?.feedback_ms ?? 1500 }

    // Keep the time, close target and the body of an open player stationary.
    opacity: Math.max(0, Math.min(1, progress * 2 - 1, (width - clockWidth - 144) / 24))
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
        anchors.rightMargin: 16 + 30 * root.reveal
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

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

Item {
    id: root
    required property var dynamic
    required property StatusWidget activity
    required property bool panelActive
    signal popupRequested()
    readonly property var skin: Style.bar.clock ?? ({})
    readonly property real restingWidth: skin.padding === undefined ? Math.max(86, label.implicitWidth + 40)
                                                                  : label.implicitWidth + 2 * skin.padding
    readonly property MediaState media: activity?.provider as MediaState
    readonly property int artSize: Math.round(height * 0.61)
    readonly property real room: dynamic?.room ?? 0
    readonly property real inset: (restingWidth - label.implicitWidth) / 2
    readonly property real needed: artSize + Math.max(6, 20 - inset)
    readonly property bool expanded: !!media?.available && (media.active || panelActive) && room >= needed
    // A resize can take space away faster than the close animation.
    readonly property real extension: Math.min(room, Math.round(needed * fold))
    property real fold: expanded ? 1 : 0
    Behavior on fold {
        enabled: !Style.reduced
        NumberAnimation {
            duration: 320
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.34, 0.1, 0.28, 1, 1, 1]
        }
    }
    width: restingWidth + 2 * extension
    height: Style.diameter

    SystemClock { id: time; precision: SystemClock.Minutes }
    Text {
        id: label
        anchors.centerIn: parent
        text: Qt.formatTime(time.date, "HH:mm")
        color: root.skin.color ?? Style.ink
        font.family: root.skin.font ?? Style.family
        font.pixelSize: root.skin.font_size ?? 15
        font.weight: root.skin.font_weight ?? Font.Bold
        font.letterSpacing: root.skin.letter_spacing ?? 0
        scale: pointer.pressed && !Style.reduced ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 100; easing.type: Easing.OutCubic } }
    }

    Loader {
        anchors.fill: parent
        active: root.expanded || root.fold > 0
        // Fade the two ends before either reaches the time.
        opacity: Math.max(0, Math.min(1, root.fold * 2, (root.inset + root.extension - root.artSize - 10) / 10))
        visible: opacity > 0 && root.room >= root.needed
        sourceComponent: Item {
            id: ends
            readonly property bool paused: !root.media?.active
            Item {
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                width: root.artSize; height: width
                Glyph {
                    anchors.centerIn: parent
                    choices: root.media?.iconChoices ?? []
                    fallback: root.media?.fallback ?? "♪"
                    family: root.activity?.spec.font ?? Style.family
                    size: Math.round(root.artSize * 0.8)
                    tint: label.color
                    visible: cover.status !== Image.Ready
                }
                Image {
                    id: cover
                    anchors.fill: parent
                    source: root.media ? root.media.artUrl : ""
                    asynchronous: true
                    sourceSize: Qt.size(192, 192)
                    fillMode: Image.PreserveAspectCrop
                    clip: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { enabled: !Style.reduced; NumberAnimation { duration: 150 } }
                }
                // Round the thumbnail on solid surfaces without a shader layer.
                Rectangle {
                    readonly property var fill: root.dynamic?.surface.style.background ?? Style.paper
                    anchors.fill: parent
                    anchors.margins: -3
                    color: "transparent"
                    radius: 8
                    border.width: 3
                    border.color: Array.isArray(fill) ? "transparent" : fill
                    visible: cover.status === Image.Ready && border.color.a === 1
                }
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.right
                anchors.horizontalCenterOffset: -10 - root.artSize / 2
                spacing: 2
                height: root.artSize
                Repeater {
                    model: ends.paused ? [12, 12] : [6, 14, 10, 16, 7]
                    Rectangle {
                        required property int modelData
                        anchors.verticalCenter: parent.verticalCenter
                        width: ends.paused ? 4 : 2
                        height: modelData
                        radius: 1
                        color: root.activity?.spec.active_color ?? Style.accent
                    }
                }
            }
        }
    }

    MouseArea {
        id: pointer
        readonly property real padding: root.dynamic?.surface.style.padding ?? 9
        anchors.fill: parent
        anchors.leftMargin: -padding
        anchors.rightMargin: -padding
        anchors.topMargin: root.dynamic?.surface.shape === "notch" ? -Style.top : 0
        enabled: !!root.activity?.visible
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popupRequested()
        Accessible.role: Accessible.Button
        Accessible.name: label.text + " " + (root.activity?.provider?.title ?? "")
        Accessible.onPressAction: root.popupRequested()
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

Item {
    id: root
    required property var dynamic
    required property StatusWidget activity
    required property PopupHost host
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
    readonly property bool expanded: !!media?.available && (media.active || (panelActive && host.opened)) && room >= needed
    readonly property real reveal: panelActive ? host.reveal : 0
    readonly property real padding: dynamic?.surface.style.padding ?? 9
    readonly property real openExtension: (host.targetWidth - restingWidth) / 2 - padding
    readonly property alias feedback: meter
    readonly property real compact: Math.round(needed * fold * (1 - meter.progress) + meter.extension * meter.progress)
    // A resize can take space away faster than the close animation.
    readonly property real extension: Math.min(room, compact * (1 - reveal) + openExtension * reveal)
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
        active: root.expanded || root.fold > 0 || root.reveal > 0
        // Fade the two ends before either reaches the time.
        opacity: Math.max(0, Math.min(1, (root.fold + root.reveal) * 2, (root.inset + root.extension - root.artSize - 10) / 10))
        visible: opacity > 0 && root.room >= root.needed
        sourceComponent: Item {
            id: ends
            readonly property bool paused: !root.media?.active
            // Keep one cover throughout the fold. Follow the page when the
            // player chooser scrolls, clipping at the bottom of the header.
            Item {
                x: -root.padding
                opacity: Math.max(1 - meter.progress * 2, Math.min(1, root.reveal * 2))
                y: root.height * root.reveal
                width: parent.width + 2 * root.padding
                height: 72
                clip: root.reveal > 0
                MediaTile {
                    media: root.media
                    paper: root.dynamic?.surface.style.background ?? Style.paper
                    x: (root.padding + 10) * (1 - root.reveal) + 21 * root.reveal
                    y: (root.height - root.artSize) / 2 * (1 - root.reveal)
                       + (8 - (root.activity?.page.scrollOffset ?? 0)) * root.reveal
                    width: root.artSize + (58 - root.artSize) * root.reveal
                }
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                anchors.horizontalCenter: parent.right
                anchors.horizontalCenterOffset: -10 - root.artSize / 2
                opacity: Math.max(0, 1 - root.reveal * 3 - meter.progress * 2)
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
        anchors.fill: parent
        anchors.leftMargin: -root.padding
        anchors.rightMargin: -root.padding
        anchors.topMargin: root.dynamic?.surface.shape === "notch" ? -Style.top : 0
        enabled: !!root.activity?.visible
        hoverEnabled: enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: root.popupRequested()
        Accessible.role: Accessible.Button
        Accessible.name: label.text + " " + (root.activity?.provider?.title ?? "")
        Accessible.onPressAction: root.popupRequested()
    }

    // Keep the icon fixed so eliding the name never schedules a row layout during the fold.
    Item {
        x: 16 - root.padding
        height: parent.height
        opacity: Math.max(0, (root.reveal - 0.65) / 0.35 - meter.progress * 2)
        visible: opacity > 0
        Glyph {
            id: playerIcon
            anchors.verticalCenter: parent.verticalCenter
            choices: root.media?.iconChoices ?? []
            fallback: root.media?.fallback ?? "♪"
            size: 16
            tint: root.media?.tones.accent ?? Style.accent
        }
        Text {
            x: playerIcon.width + 7
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, (root.width - label.width) / 2 + root.padding - 50)
            text: root.media?.playerName ?? ""
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: label.font.family
            font.pixelSize: 12
            color: root.media?.tones.accent ?? Style.accent
        }
    }
    IslandFeedback {
        id: meter
        x: -root.padding
        width: root.width + 2 * root.padding
        height: root.height
        dynamic: root.dynamic
        extension: Math.max(root.needed, (Math.max(240, label.width + 176) - root.restingWidth) / 2 - root.padding)
        reveal: root.reveal
        clockWidth: label.width
        family: label.font.family
        ink: label.color
    }
    PopupCloseButton {
        x: root.width + root.padding - width - 3
        y: (root.height - height) / 2
        opacity: Math.max(0, (root.reveal - 0.65) / 0.35)
        visible: opacity > 0
        enabled: root.host.opened
        tones: root.media?.tones ?? Style
        title: root.media?.title ?? ""
        onDismissed: root.host.dismiss()
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Rectangle {
    id: card
    required property var tones
    required property int index
    required property string key
    required property string app
    required property string summary
    required property string body
    required property bool urgent
    required property bool unread
    required property double time
    required property string age
    required property bool expanded
    required property bool animate
    required property bool scrolling
    property real presence: 1
    readonly property bool hovered: pointer.containsMouse && !scrolling
    readonly property bool expandable: title.truncated || (detail.visible && detail.truncated)
    property real reveal: expanded ? 1 : 0
    signal pressed()
    signal toggle(bool mouse)
    signal dismissed()

    height: content.implicitHeight + 22
    radius: 12
    color: "transparent"
    PressFace {
        id: face
        anchors.fill: parent
        radius: card.radius
        down: card.expandable && pointer.pressed && pointer.containsMouse
        motionEnabled: card.tones.motionEnabled
        // Fade the highlight over a stable base. Interpolating the translucent
        // ink directly into the hover color flashes bright midway through.
        color: colorFade.value
        ColorFade {
            id: colorFade
            motionEnabled: card.tones.motionEnabled && !card.scrolling
            target: card.hovered ? card.tones.line : Qt.alpha(card.tones.line, 0)
        }
        Rectangle {
            z: -1
            anchors.fill: parent
            radius: parent.radius
            color: Qt.alpha(card.tones.ink, 0.055)
        }
    }
    border.width: FocusMode.keyboard && ListView.view.activeFocus && ListView.isCurrentItem ? tones.focusWidth : 0
    border.color: tones.accent
    transform: Translate {
        id: swipeOffset
        y: Style.reduced ? 0 : (card.presence - 1) * 8
    }
    opacity: presence * presence * Math.max(0, 1 - Math.pow(swipeOffset.x / Math.max(1, width), 2))
    ListView.delayRemove: exit.running
    Accessible.role: expandable ? Accessible.Button : Accessible.StaticText
    Accessible.name: [unread ? "New" : "", app, summary, body].filter(Boolean).join(". ")
    Accessible.description: !expandable ? "" : expanded ? "Collapse message" : "Expand message"
    Accessible.onPressAction: if (expandable) toggle(false)

    Behavior on reveal {
        enabled: card.animate && card.tones.motionEnabled && !Style.reduced
        NumberAnimation {
            duration: card.expanded ? 190 : 145
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }

    component Caption: Text {
        textFormat: Text.PlainText
        elide: Text.ElideRight
        maximumLineCount: 1
        font.family: card.tones.family
        font.pixelSize: 12
        color: card.tones.muted
    }

    // Measure the single-line preview independently. Its ellipsis and the
    // wrapped text can then trade places without reflowing on every frame.
    component Message: Item {
        id: line
        required property string value
        property bool heading: false
        readonly property real firstLineHeight: preview.implicitHeight
        readonly property bool truncated: preview.truncated
        width: parent.width
        height: preview.implicitHeight + (full.implicitHeight - preview.implicitHeight) * card.reveal
        clip: truncated
        Caption {
            id: preview
            width: parent.width
            text: line.value
            font.pixelSize: line.heading ? 14 : 13
            font.bold: line.heading
            color: line.heading ? card.tones.ink : card.tones.muted
            opacity: line.truncated ? 1 - card.reveal : 1
        }
        Text {
            id: full
            width: parent.width
            visible: line.truncated && card.reveal > 0
            opacity: card.reveal
            text: line.value
            textFormat: Text.PlainText
            font: preview.font
            color: preview.color
            wrapMode: Text.Wrap
        }
    }

    Column {
        id: content
        parent: face
        x: 12; y: 11
        width: parent.width - 24
        spacing: 5
        Item {
            width: parent.width; height: 16
            Caption {
                id: appName
                width: Math.max(0, stamp.x - x - 8)
                text: card.app || "Notification"
                color: card.tones.accent
            }
            Caption {
                id: stamp
                anchors.right: parent.right
                anchors.rightMargin: card.expandable ? 21 : 0
                color: card.urgent ? Style.readable(Style.palette.red, card.tones) : card.tones.muted
                font.bold: card.urgent
                text: (card.urgent ? "Urgent · " : "") + card.age
            }
            Glyph {
                visible: card.expandable
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                family: card.tones.family
                icon: "󰅀"; fallback: "v"; size: 16
                tint: card.hovered || card.expanded ? card.tones.accent : card.tones.muted
                rotation: 180 * card.reveal
            }
        }
        Item {
            width: parent.width
            height: title.height
            UnreadDot {
                visible: card.unread
                y: (title.firstLineHeight - height) / 2
            }
            Message {
                id: title
                x: card.unread ? 12 : 0
                width: parent.width - x
                heading: true
                value: card.summary || card.body
            }
        }
        Message {
            id: detail
            visible: !!card.summary && !!card.body
            value: card.body
        }
    }
    PanelHint {
        tones: card.tones
        label: card.app
        requested: appName.truncated && card.hovered && pointer.mouseY < 32 && !pointer.pressed
    }
    SwipeDismiss {
        offset: swipeOffset
        distance: card.width
        animate: card.tones.motionEnabled && !Style.reduced
        onDismissed: {
            if (animate) exit.start()
            card.dismissed()
        }
    }
    ParallelAnimation {
        id: exit
        NumberAnimation {
            target: swipeOffset; property: "x"; to: Math.sign(swipeOffset.x) * card.width
            duration: 155; easing.type: Easing.OutCubic
        }
        // Close the gap once the text has cleared the edge of the list.
        SequentialAnimation {
            PauseAnimation { duration: 100 }
            NumberAnimation {
                target: card; property: "height"; to: 0
                duration: 175; easing.type: Easing.OutCubic
            }
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: card.expandable ? Qt.PointingHandCursor : Qt.ArrowCursor
        onPressed: card.pressed()
        onClicked: if (card.expandable) card.toggle(true)
    }
}

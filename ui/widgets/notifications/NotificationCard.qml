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
    // Fade the highlight over a stable base. Interpolating the translucent
    // ink directly into the hover color flashes bright midway through.
    color: hovered ? tones.line : Qt.alpha(tones.line, 0)
    Rectangle {
        z: -1
        anchors.fill: parent
        radius: parent.radius
        color: Qt.alpha(card.tones.ink, 0.055)
    }
    border.width: ListView.view.activeFocus && ListView.isCurrentItem ? tones.focusWidth : 0
    border.color: tones.accent
    scale: expandable && pointer.pressed && tones.motionEnabled && !Style.reduced ? 0.98 : 1
    transform: Translate {
        id: offset
        y: Style.reduced ? 0 : (card.presence - 1) * 8
    }
    opacity: presence * presence * Math.max(0, 1 - Math.pow(offset.x / Math.max(1, width), 2))
    ListView.delayRemove: exit.running
    Accessible.role: expandable ? Accessible.Button : Accessible.StaticText
    Accessible.name: [unread ? "New" : "", app, summary, body].filter(Boolean).join(". ")
    Accessible.description: !expandable ? "" : expanded ? "Collapse message" : "Expand message"
    Accessible.onPressAction: if (expandable) toggle(false)

    HoverFade on color { enabled: card.tones.motionEnabled && !card.scrolling }
    Behavior on scale {
        enabled: card.tones.motionEnabled && !Style.reduced
        NumberAnimation { duration: pointer.pressed ? Style.pressMs : Style.feedbackMs; easing.type: Easing.OutCubic }
    }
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
    // Keep the list in charge of vertical flicks. A horizontal grab cancels
    // the pending click, including when a short pull returns to rest.
    DragHandler {
        target: null
        yAxis.enabled: false
        cursorShape: Qt.ClosedHandCursor
        property real start: 0
        property double lastMove: 0
        onActiveChanged: if (active) {
            settle.stop()
            start = offset.x
        }
        onActiveTranslationChanged: if (active) {
            offset.x = start + activeTranslation.x
            lastMove = Date.now()
        }
        // A pause before release discards the velocity of the last movement.
        onGrabChanged: (transition, point) => {
            if (transition === PointerDevice.UngrabExclusive)
                card.releaseSwipe(Date.now() - lastMove < 90 ? point.velocity.x : 0)
            else if (transition === PointerDevice.CancelGrabExclusive)
                card.releaseSwipe(0, true)
        }
    }
    function releaseSwipe(velocity, canceled = false) {
        const distance = Math.abs(offset.x)
        const flick = distance >= 20 && Math.sign(offset.x) * velocity > 550
        if (canceled || (distance < width / 3 && !flick)) {
            if (Style.reduced || !tones.motionEnabled) offset.x = 0
            else settle.start()
            return
        }
        if (tones.motionEnabled && !Style.reduced) exit.start()
        dismissed()
    }
    NumberAnimation {
        id: settle
        target: offset; property: "x"; to: 0
        duration: 210
        easing.type: Easing.OutCubic
    }
    ParallelAnimation {
        id: exit
        NumberAnimation {
            target: offset; property: "x"; to: Math.sign(offset.x) * card.width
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

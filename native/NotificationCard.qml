pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: card
    required property var tones
    required property int index
    required property string key
    required property string app
    required property string summary
    required property string body
    required property bool urgent
    required property bool live
    required property double time
    required property string age
    required property bool expanded
    required property bool animate
    required property bool scrolling
    readonly property bool hovered: pointer.containsMouse && !scrolling
    readonly property bool expandable: title.truncated || (detail.visible && detail.truncated)
    property real reveal: expanded ? 1 : 0
    signal pressed()
    signal toggle(bool mouse)

    height: content.implicitHeight + 22
    radius: 12
    color: hovered ? tones.line : Qt.alpha(tones.ink, 0.055)
    border.width: ListView.view.activeFocus && ListView.isCurrentItem ? 1 : 0
    border.color: tones.accent
    scale: pointer.pressed && !Style.reduced ? 0.985 : 1
    Accessible.role: expandable ? Accessible.Button : Accessible.StaticText
    Accessible.name: [app, summary, body].filter(Boolean).join(". ")
    Accessible.description: !expandable ? "" : expanded ? "Collapse message" : "Expand message"
    Accessible.onPressAction: if (expandable) toggle(false)

    Behavior on color { ColorAnimation { duration: 90 } }
    Behavior on scale { NumberAnimation { duration: 105; easing.type: Easing.OutCubic } }
    Behavior on reveal {
        enabled: card.animate && !Style.reduced
        NumberAnimation {
            duration: card.expanded ? 190 : 145
            easing.type: Easing.BezierSpline
            easing.bezierCurve: [0.23, 1, 0.32, 1, 1, 1]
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
            Rectangle {
                visible: card.live
                anchors.verticalCenter: parent.verticalCenter
                width: 6; height: 6; radius: 3
                color: card.tones.accent
            }
            Caption {
                x: card.live ? 12 : 0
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
        Message {
            id: title
            heading: true
            value: card.summary || card.body
        }
        Message {
            id: detail
            visible: !!card.summary && !!card.body
            value: card.body
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: card.expandable
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPressed: card.pressed()
        onClicked: card.toggle(true)
    }
}

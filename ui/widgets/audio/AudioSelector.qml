pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import "../.."

ComboBox {
    id: root
    required property var tones
    required property AudioDevice channel
    model: channel.devices
    currentIndex: channel.devices.indexOf(channel.node)
    displayText: channel.title(channel.node)
    enabled: count > 1 || (count > 0 && !channel.node)
    property bool pointerDismissal: false
    property bool outsidePress: false
    Keys.onPressed: event => {
        pointerDismissal = outsidePress = false
        event.accepted = false
    }
    onEnabledChanged: if (!enabled) popup.close()
    onActivated: index => channel.select(channel.devices[index])
    hoverEnabled: true
    padding: 4
    spacing: 5
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    // ComboBox still considers the menu open during exit. Resume from the
    // visible frame if the user taps the selector again before it finishes.
    TapHandler {
        enabled: closing.running
        onTapped: {
            menu.resuming = true
            menu.initialScale = menu.scale
            menu.initialOpacity = menu.opacity
            Qt.callLater(menu.open)
        }
    }
    background: Rectangle {
        radius: 8
        color: root.hovered || root.down ? root.tones.line : "transparent"
        border.width: root.visualFocus && !root.down ? root.tones.focusWidth : 0
        border.color: root.tones.accent
    }
    contentItem: Text {
        text: root.displayText
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        font.family: root.tones.family
        font.pixelSize: 14
        color: root.down ? root.tones.accent : root.tones.ink
    }
    indicator: Glyph {
        visible: root.enabled
        x: root.width - width - 4
        anchors.verticalCenter: parent.verticalCenter
        family: root.tones.family
        icon: "󰅀"
        fallback: "v"
        size: 15
        tint: root.tones.muted
        rotation: root.down ? 180 : 0
        Behavior on rotation {
            enabled: !Style.reduced && !root.visualFocus
            NumberAnimation { duration: 150; easing.type: Easing.OutCubic }
        }
    }

    popup: Popup {
        id: menu
        property bool above: false
        property bool resuming: false
        property real initialScale: 0.96
        property real initialOpacity: 0
        function clearPress() { root.pointerDismissal = root.outsidePress = false }
        Overlay.onPressed: {
            if (!visible) return
            root.outsidePress = true
            Qt.callLater(() => root.outsidePress = false)
        }
        onClosed: {
            clearPress()
            resuming = false
            initialScale = 0.96
            initialOpacity = 0
        }
        property real available: 140
        x: (root.width - width) / 2 + 10
        y: above ? -height - 4 : root.height + 4
        width: Math.max(190, root.width + 47)
        height: Math.min(available, Math.min(root.count, 3.5) * 34 + 2 * padding)
        padding: 5
        transformOrigin: above ? Popup.BottomLeft : Popup.TopLeft
        // Qt draws the menu in the window overlay, outside the page's scroll clip.
        // Keep it inside Pleat's input region even on a short, scrolled page.
        onAboutToShow: {
            clearPress()
            let page = root.parent
            while (page && !(page instanceof PopupPage)) page = page.parent
            if (!page) return
            const top = root.mapToItem(page, 0, 0).y
            const bottom = page.height - top - root.height
            above = top > bottom
            available = Math.max(44, Math.max(top, bottom) - 10)
        }
        enter: resuming || (!Style.reduced && !root.visualFocus) ? opening : null
        property Transition opening: Transition {
            NumberAnimation {
                property: "scale"; from: menu.initialScale; to: 1
                duration: Style.reduced ? 0 : Style.navigationMs
                easing.type: Easing.OutCubic
            }
            NumberAnimation {
                property: "opacity"; from: menu.initialOpacity; to: 1
                duration: Style.reduced ? Style.feedbackMs : 135
                easing.type: Easing.OutCubic
            }
        }
        exit: (root.pointerDismissal || root.outsidePress) && root.enabled && root.tones.motionEnabled !== false
            ? closing : null
        property Transition pointerExit: Transition {
            id: closing
            NumberAnimation {
                property: "opacity"; to: 0
                duration: Style.reduced ? Style.feedbackMs : Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
            NumberAnimation {
                property: "scale"; to: Style.reduced ? 1 : 0.98
                duration: Style.reduced ? 0 : Style.navigationMs
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Style.feedbackEase
            }
        }
        background: Rectangle {
            radius: 13
            color: Qt.tint(root.tones.paper, Qt.alpha(root.tones.ink, 0.08))
            border.color: Qt.alpha(root.tones.ink, 0.15)
        }
        contentItem: ListView {
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: root.delegateModel
            currentIndex: root.highlightedIndex
            highlightMoveDuration: 0
        }
    }
    delegate: ItemDelegate {
        id: option
        enabled: !closing.running
        TapHandler {
            gesturePolicy: TapHandler.DragThreshold
            onPressedChanged: {
                if (pressed) root.pointerDismissal = true
                else Qt.callLater(menu.clearPress)
            }
            onCanceled: menu.clearPress()
        }
        required property var modelData
        required property int index
        readonly property bool selected: modelData === root.channel.node
        width: ListView.view.width; height: 34
        padding: 8
        text: root.channel.title(modelData)
        highlighted: root.highlightedIndex === index
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: Rectangle {
            radius: 8
            color: option.highlighted ? Qt.alpha(root.tones.ink, 0.1) : "transparent"
            border.width: option.highlighted && root.visualFocus ? root.tones.focusWidth : 0
            border.color: root.tones.accent
        }
        contentItem: Text {
            text: option.text
            textFormat: Text.PlainText
            elide: Text.ElideRight
            verticalAlignment: Text.AlignVCenter
            leftPadding: 24; rightPadding: 20
            font.family: root.tones.family
            font.pixelSize: 13
            color: option.selected ? root.tones.accent : root.tones.ink
            Glyph {
                anchors.verticalCenter: parent.verticalCenter
                family: root.tones.family
                icon: !root.channel.output ? "󰍬" : root.channel.headphones(option.modelData) ? "󰋋" : ""
                fallback: root.channel.output ? "Vol" : "Mic"
                tint: parent.color
                size: 16
            }
            Glyph {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: option.selected
                family: root.tones.family
                icon: "󰄬"
                fallback: "✓"
                tint: root.tones.accent
                size: 16
            }
        }
    }
}

pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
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
    // The meter already gates its opacity on the space beside the clock.
    waitForExpansion: !!status
    property int level: 0
    property bool muted: false
    // Omarchy sends readings without key-up events. Allow some jitter around
    // its roughly 100 ms repeats, independently of the overlay lifetime.
    Timer { id: repeatWindow; interval: 150 }
    property bool continuing: false
    property real fillLevel: muted ? 0 : level
    Behavior on fillLevel {
        enabled: root.continuing && root.animate && !Style.reduced
        onEnabledChanged: if (!enabled) glide.complete()
        NumberAnimation {
            id: glide
            duration: Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }
    property var status: null
    // Measure the destination immediately for IPC, even while the previous
    // message is fading out.
    property var displayed: null
    TextMetrics { id: nameMetrics; font: caption.font; text: root.status?.label ?? "" }
    TextMetrics { id: valueMetrics; font: stateLabel.font; text: root.status?.value.toLowerCase() ?? "" }
    // Reserve the width of "off" so a quick on/off toggle keeps the edges still.
    readonly property real contentWidth: glyph.width + 2 * info.spacing + Math.ceil(nameMetrics.advanceWidth)
        + Math.max(22, Math.ceil(valueMetrics.advanceWidth))
    readonly property real preferredWidth: status ? Math.max(148, contentWidth + 42) : Math.max(240, clockWidth + 176)
    property real displayExtension: extension
    IslandResize on displayExtension {
        enabled: root.animate && !Style.reduced && root.progress > 0
    }
    readonly property real swap: status ? fade : 0
    showing: expiry.running && accepts(provider)

    function configured(widget) {
        return !!widget && !!dynamic?.feedback?.includes(widget.spec.id)
    }

    function accepts(widget) {
        return configured(widget) && widget.available && clock.meterRoom >= extension
    }

    function showStatus(widget, label, value, icon = "") {
        return show(widget, 0, false, {label, value, icon, widget})
    }

    function show(widget, percent, silent, message = null) {
        const previous = status
        continuing = repeatWindow.running && showing && reading.visible && provider === widget
            && !previous && !message && !muted && !silent
        status = message
        if (!accepts(widget)) {
            // A newer adjustment supersedes the old reading even when Omarchy shows it.
            expiry.stop()
            status = previous
            return false
        }
        provider = widget
        level = percent
        muted = silent
        if (message || silent) repeatWindow.stop()
        else repeatWindow.restart()
        if (animate && reading.visible && status && displayed && status.label !== displayed.label) {
            fadeIn.stop()
            fadeOut.start()
        } else {
            fadeOut.stop()
            displayed = message
            if (animate && status && info.opacity < 1) {
                fadeIn.start()
            } else {
                fadeIn.stop()
                info.opacity = 1
            }
        }
        expiry.restart()
        return true
    }
    NumberAnimation {
        id: fadeOut
        target: info
        property: "opacity"
        to: 0
        duration: Style.islandFadeMs
        onFinished: {
            root.displayed = root.status
            fadeIn.start()
        }
    }
    NumberAnimation {
        id: fadeIn
        target: info
        property: "opacity"
        to: 1
        duration: Style.islandFadeMs
    }
    onDynamicChanged: if (!configured(provider)) expiry.stop()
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
        opacity: root.status
            ? Math.max(0, Math.min(root.swap * 2 - 1, (width - root.contentWidth - 8) / 16))
            : Math.max(0, Math.min(root.fade, (width - root.clockWidth - 144) / 24))
        visible: opacity > 0
        component Label: Text {
            anchors.verticalCenter: parent.verticalCenter
            font.family: root.family
            font.pixelSize: 12
            color: root.ink
        }
        Row {
            id: info
            readonly property WidgetState sourceWidget: root.displayed?.widget ?? root.provider
            x: root.displayed ? (parent.width - width) / 2 : 16
            anchors.verticalCenterOffset: root.displayed && !Style.reduced ? 3 * (1 - root.fade) : 0
            anchors.verticalCenter: parent.verticalCenter
            spacing: 7
            Glyph {
                id: glyph
                anchors.verticalCenter: parent.verticalCenter
                choices: root.displayed?.icon ? [root.displayed.icon] : info.sourceWidget?.iconChoices ?? []
                visible: !root.displayed?.icon || !!selected
                fallback: info.sourceWidget?.fallback ?? ""
                family: info.sourceWidget?.spec.font ?? root.family
                size: 16
                tint: info.sourceWidget?.spec.active_color ?? Style.accent
            }
            Label {
                id: caption
                text: root.displayed?.label ?? (root.muted ? "Muted" : root.level + "%")
            }
            Label {
                id: stateLabel
                visible: !!root.displayed
                text: root.displayed?.value.toLowerCase() ?? ""
                color: glyph.tint
                font.weight: Font.DemiBold
            }
        }
        Rectangle {
            id: track
            visible: !root.status
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            anchors.rightMargin: 16
            width: Math.min(64, Math.max(0, (root.width - root.clockWidth) / 2 - anchors.rightMargin - 10))
            height: 5
            radius: height / 2
            color: Qt.alpha(root.ink, 0.2)
            readonly property real fraction: Math.max(0, Math.min(1, root.fillLevel / 100))
            ClippingRectangle {
                id: mask
                anchors.fill: parent
                radius: track.radius
                color: "transparent"
                visible: GraphicsInfo.api !== GraphicsInfo.Software
            }
            Rectangle {
                // Slide a full capsule behind the rounded mask. The software
                // backend has no shader masks, so draw the visible portion there.
                parent: mask.visible ? mask.contentItem : track
                width: mask.visible ? track.width : track.width * track.fraction
                height: track.height
                radius: track.radius
                transform: Translate { x: mask.visible ? track.width * (track.fraction - 1) : 0 }
                color: root.provider?.spec.active_color ?? Style.accent
            }
        }
    }
}

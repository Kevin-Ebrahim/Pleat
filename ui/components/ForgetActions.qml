import QtQuick
import ".."

Item {
    id: root
    required property var tones
    required property string actionLabel
    required property bool canAct
    required property bool canForget
    property bool showForget: true
    property bool primary: false
    property bool confirming: false
    readonly property real choiceWidth: (width - 8) / 2
    property real confirmationOpacity: 1
    signal confirmRequested()
    signal triggered(bool forget)

    width: parent.width
    height: 36
    onConfirmingChanged: if (!confirming) fade.complete()
    function requestForget(byPointer) {
        if (!keep.visible || !keep.enabled) return
        confirming = true
        if (!byPointer) keep.forceActiveFocus()
    }
    function cancelForget(byPointer = false) {
        if (!confirming) return false
        confirming = false
        if (byPointer) root.forceActiveFocus()
        else keep.forceActiveFocus()
        return true
    }
    NumberAnimation {
        id: fade
        target: root; property: "confirmationOpacity"; from: 0; to: 1
        duration: !root.tones.motionEnabled ? 0 : Style.reduced ? Style.feedbackMs : Style.confirmationMs
        onDurationChanged: complete()
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Style.feedbackEase
    }

    // A second press in the same place always keeps the device or network.
    PanelButton {
        id: keep
        anchors.verticalCenter: parent.verticalCenter
        height: 34
        width: root.choiceWidth
        secondary: root.confirming
        visible: root.showForget
        enabled: root.canForget
        tones: root.tones
        fontSize: 13
        label: root.confirming ? "Keep" : "Forget…"
        labelOpacity: root.confirmationOpacity
        onVisibleChanged: if (!visible) root.confirming = false
        onEnabledChanged: if (!enabled) root.confirming = false
        onActivated: {
            if (!visible || !enabled || root.cancelForget(pointerActivation)) return
            root.confirmRequested()
            root.requestForget(pointerActivation)
            if (pointerActivation && fade.duration) fade.start()
        }
    }
    PanelButton {
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        height: 34
        width: keep.visible ? root.choiceWidth : Math.min(122, parent.width)
        tones: root.tones
        fontSize: 13
        labelColor: root.confirming ? Qt.tint(tones.ink, Qt.alpha(Style.config.theme.palette.red, 0.45))
            : primary ? tones.paper : tones.ink
        backgroundColor: root.confirming ? Qt.alpha(Style.config.theme.palette.red, 0.14) : Qt.alpha(tones.ink, 0.08)
        highlightColor: root.confirming ? Qt.alpha(Style.config.theme.palette.red, 0.28) : tones.line
        primary: root.primary && !root.confirming
        enabled: root.confirming ? keep.visible && keep.enabled : root.canAct
        label: root.confirming ? "Forget" : root.actionLabel
        labelOpacity: root.confirmationOpacity
        onActivated: {
            if (!enabled) return
            const forget = root.confirming
            root.confirming = false
            root.triggered(forget)
        }
    }
}

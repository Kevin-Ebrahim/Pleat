pragma ComponentBehavior: Bound
import QtQuick
import ".."

PopupTarget {
    id: root
    required property BarClock clock
    required property bool leading
    property bool overflow: false
    readonly property PopupHost host: clock.host
    readonly property StatusWidget current: overflow ? null : leading ? clock.model.primary : clock.model.secondary
    readonly property var choices: overflow ? clock.trailingBadges : clock.model.choices(current)
    readonly property bool available: choices.length > 1
    readonly property bool showing: host.owner === root
    // Keep the button beside the resting island. The panel grows around
    // it, so a second click always lands on the same control.
    readonly property bool button: !overflow && available && (!leading || clock.model.groups.length === 2 || showing)
        && clock.target > 0 && clock.target + width + 2 * clearance <= clock.room
    // Only the visible button follows the animation. Size the popup once
    // for its destination, independent of the intermediate button positions.
    readonly property real clearance: 5
    readonly property real base: clock.restingWidth / 2 + clock.padding + clearance
    readonly property real extension: leading ? clock.compact : clock.rightCompact
    readonly property real offset: visible ? base + extension : 0
    readonly property real extent: visible ? extension + width + 2 * clearance : 0
    readonly property real center: (clock.timeWidget?.x ?? 0) + clock.restingWidth / 2
    readonly property real panelWidth: available && !overflow ? Math.max(Style.popupWidth, 2 * (base + clock.closedTarget + width + clearance)) : Style.popupWidth
    readonly property var duration: (current ?? clock.timeWidget)?.spec.popup?.duration ?? choices[0]?.spec.popup?.duration
    x: leading ? center - offset - width : center + offset
    y: clock.y
    width: Style.diameter
    height: width
    visible: opacity > 0
    enabled: button && opacity > 0.9 && !clock.feedback.showing
    opacity: button && (!clock.panelActive || showing) && !clock.feedback.showing ? 1 : 0
    Behavior on opacity {
        enabled: !Style.reduced && root.provider.tones.motionEnabled && !(root.host.instant && root.clock.panelActive)
        NumberAnimation {
            duration: Style.feedbackMs
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Style.feedbackEase
        }
    }

    spec: ({id: overflow ? "bar.activities.more" : leading ? "bar.activities.left" : "bar.activities.right", label: "Activities",
            popup: {width: panelWidth, duration: root.duration}})
    provider: WidgetState {
        spec: root.spec
        panel: Component {
            ChoiceList {
                id: list
                tones: root.provider.tones
                current: root.current
                options: root.choices.map(item => ({value: item, icon: item.provider.icon, fallback: item.provider.fallback}))
                labelFor: option => option.value?.provider?.title ?? ""
                detailFor: option => {
                    const widget = option.value?.provider
                    return widget instanceof MediaState ? (widget.active ? "Playing" : "Paused") : widget?.activityText ?? ""
                }
                onChosen: value => {
                    if (!root.showing || !root.host.opened) return
                    if (root.overflow) {
                        root.clock.popupRequested(value, !byPointer)
                        return
                    }
                    root.host.dismiss(!byPointer)
                    root.clock.model.replace(root.current, value)
                }
                Component.onCompleted: if (root.host.instant) Qt.callLater(list.focusCurrent, root.current ?? root.choices[0])
            }
        }
        compactPanel: panel
    }

    function toggle(immediate) {
        if (available) host.toggle(root, clock.timeWidget, clock, false, immediate)
    }
    onAvailableChanged: if (!available && showing) host.dismiss(true)

    Surface {
        anchors.fill: parent
        skin: root.clock.dynamic?.surface.style ?? ({})
        opacity: root.showing ? 1 - root.clock.reveal : 1
    }
    PanelIconButton {
        anchors.centerIn: parent
        width: Math.min(32, parent.width - 4)
        height: width
        hitMargin: (parent.width - width) / 2
        radius: width / 2
        backgroundColor: root.showing ? Qt.alpha(tones.accent, 0.15) : "transparent"
        tones: root.provider.tones
        label: root.leading ? "Switch left activity" : "Switch right activity"
        icon: "󰧾"
        fallback: "…"
        onActivated: byPointer => root.toggle(!byPointer)
    }
}

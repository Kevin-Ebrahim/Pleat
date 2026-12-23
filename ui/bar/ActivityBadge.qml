pragma ComponentBehavior: Bound
import QtQuick
import ".."

MouseArea {
    id: badge
    required property var clock
    required property bool leading
    property bool lower: false
    readonly property bool split: leading && clock.splitBadges
    readonly property int count: clock.trailingBadges.length
    readonly property bool overflow: !leading && count > 1
    readonly property StatusWidget sourceWidget: lower ? (split ? clock.badges[2] : null) : clock.badges[leading ? 0 : 1] ?? null
    // Keep the second capture visible above the overflow count.
    readonly property bool stacked: overflow && !!provider?.indicatorPriority
    readonly property WidgetState provider: sourceWidget?.provider ?? null
    readonly property real inset: (clock.restingWidth - (clock.label?.width ?? 0)) / 2 + clock.padding
    readonly property real offset: (inset - width) / 2
    visible: overflow || !!provider
    width: Style.activityBadgeSize
    height: split ? parent.height / 2 : stacked ? parent.height : width
    // Feedback occupies the centre of the expanded pill, including the
    // resting clock margins. Keep badges at its outer edges.
    x: clock.feedback.showing
        ? (leading ? 2 - clock.padding : clock.width + clock.padding - width - 2)
        : clock.extension + (leading ? offset - clock.padding : clock.restingWidth + clock.padding - offset - width)
    y: split ? (lower ? height : 0) : (parent.height - height) / 2
    cursorShape: Qt.PointingHandCursor
    activeFocusOnTab: visible
    hoverEnabled: true
    Accessible.role: Accessible.Button
    Accessible.name: overflow ? (stacked ? provider.title + " and " + (count - 1) : count) + " more activities"
        : [provider?.title, provider?.activityText].filter(Boolean).join(" ")
    Accessible.onPressAction: activate(true)
    Keys.onReturnPressed: activate(true)
    Keys.onEnterPressed: activate(true)
    Keys.onSpacePressed: activate(true)
    property StatusWidget pressedWidget
    property bool pressedOverflow
    onPressed: {
        pressedWidget = sourceWidget
        pressedOverflow = overflow
    }
    onClicked: if (pressedWidget === sourceWidget && pressedOverflow === overflow) activate(false)

    function activate(immediate) {
        if (overflow) clock.overflowRequested(immediate)
        else if (sourceWidget) clock.popupRequested(sourceWidget, immediate)
    }

    PressFace {
        anchors.fill: parent
        down: badge.pressed && badge.containsMouse
        motionEnabled: badge.provider?.tones.motionEnabled ?? true
        radius: width / 2
        color: hoverFill.value
        ColorFade {
            id: hoverFill
            target: badge.containsMouse ? Style.line : "transparent"
            motionEnabled: badge.provider?.tones.motionEnabled ?? true
        }
        Loader {
            width: parent.width; height: width
            y: badge.stacked ? 3 : 0
            active: badge.visible && (!badge.overflow || badge.stacked)
            enabled: false
            scale: badge.split ? 0.85 : 1
            sourceComponent: badge.provider?.activityIndicator ?? symbol
        }
        Component {
            id: symbol
            Glyph {
                choices: badge.provider?.iconChoices ?? []
                fallback: badge.provider?.fallback ?? "?"
                family: badge.provider?.tones.family ?? Style.family
                size: 15
                tint: badge.provider?.tint ?? Style.ink
            }
        }
        Text {
            anchors.bottom: parent.bottom
            width: parent.width; height: badge.stacked ? parent.height / 2 : parent.height
            visible: badge.overflow
            text: "+" + (badge.count - (badge.stacked ? 1 : 0))
            color: Style.ink
            font.family: Style.family
            font.pixelSize: 11
            fontSizeMode: Text.HorizontalFit
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }
    FocusRing {
        tones: badge.provider?.tones ?? Style
        radius: height / 2
    }
}

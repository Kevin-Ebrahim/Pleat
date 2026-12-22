pragma ComponentBehavior: Bound
import QtQuick
import ".."

MouseArea {
    id: badge
    required property var clock
    required property bool leading
    readonly property int count: clock.badges.length
    readonly property bool overflow: !leading && count > 2
    readonly property StatusWidget sourceWidget: overflow ? null : clock.badges[leading ? 0 : 1] ?? null
    readonly property WidgetState provider: sourceWidget?.provider ?? null
    readonly property real inset: (clock.restingWidth - (clock.label?.width ?? 0)) / 2 + clock.padding
    readonly property bool tight: inset < 18 || clock.feedback.showing
    readonly property real offset: tight ? 0 : (inset - width) / 2
    visible: overflow || !!provider
    width: 18; height: width
    x: clock.extension + (leading ? offset - clock.padding : clock.restingWidth + clock.padding - offset - width)
    y: tight ? 0 : (parent.height - height) / 2
    cursorShape: Qt.PointingHandCursor
    activeFocusOnTab: visible
    hoverEnabled: true
    Accessible.role: Accessible.Button
    Accessible.name: overflow ? (count - 1) + " more activities"
        : [provider?.title, provider?.activityText].filter(Boolean).join(" ")
    Accessible.onPressAction: activate(true)
    Keys.onReturnPressed: activate(true)
    Keys.onEnterPressed: activate(true)
    Keys.onSpacePressed: activate(true)
    property StatusWidget pressedWidget
    onPressed: pressedWidget = sourceWidget
    onClicked: if (pressedWidget === sourceWidget) activate(false)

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
            anchors.fill: parent
            active: badge.visible && !badge.overflow
            enabled: false
            scale: badge.tight ? 0.75 : 1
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
            anchors.fill: parent
            visible: badge.overflow
            text: "+" + (badge.count - 1)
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

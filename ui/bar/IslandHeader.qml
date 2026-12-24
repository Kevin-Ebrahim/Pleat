import QtQuick
import ".."

// The active panel supplies controls. Both ends share the space left by the clock.
Loader {
    required property var clock
    readonly property PopupPage page: clock.panelActive && clock.host.joined ? clock.host.currentPage : null
    readonly property bool replacesHeading: !!page?.panel?.replacesIslandHeading
    readonly property bool paired: !!clock.model.secondary
    readonly property bool onRight: paired && clock.model.secondary?.provider === page?.widget
    readonly property real room: Math.max(0, (width - clock.restingWidth) / 2)
    readonly property var background: clock.dynamic?.surface.style.background
    sourceComponent: page?.panel?.islandHeader ?? null
    readonly property real inset: 12
    // Changing activities or players must not replace the open panel and lose its queue or focus.
    readonly property int controlsPerSide: clock.model.canPair && clock.host.widget instanceof MediaState ? 2 : 1
    readonly property real minimumWidth: (clock.label?.width ?? 0) + 2 * (inset + controlsPerSide * Style.panelIconButtonSize)
    x: inset - clock.padding
    width: Math.max(0, clock.width - 2 * x)
    height: clock.height
    visible: opacity > 0
    enabled: clock.host.opened && opacity > 0.9

    function primaryX(size) {
        return onRight ? width - size : 0
    }

    // When another activity occupies the far end, keep both controls together.
    function primaryRoom(action) {
        return Math.max(0, room - (paired && action.visible ? action.width : 0))
    }
    function actionX(size, primary) {
        if (!paired) return width - size
        return onRight ? primary.x - size : primary.x + primary.width
    }
}

import QtQuick
import ".."
import "../components/Scroll.js" as Scroll

QtObject {
    required property var spec
    property bool available: true
    property bool active: false
    property int activityPriority: 0
    property ActivityShortcut activityShortcut
    property int indicatorPriority: 0
    property Component activityIndicator
    property int activityIndicatorWidth: 18
    property bool activityActive: active
    property string activityText: ""
    property bool failed: false
    property string symbol: ""
    property string symbolPath: ""
    property string symbolName: ""
    property bool attention: false
    property string attentionText: ""
    property string labelSample: ""
    property bool animateIcon: false
    property bool rightActionEnabled: true
    property string suffix: ""
    property var data: ({})
    property Component panel
    property Component compactPanel
    readonly property string title: spec.label?.replace(/\s+/g, " ").trim() || spec.id
    readonly property string icon: (active ? spec.active_icon : null) ?? spec.icon ?? symbol
    readonly property var iconChoices: {
        if (!spec.icons) return [icon]
        const normal = spec.icons.icon ?? []
        const enabled = active ? spec.icons.active_icon ?? [] : []
        return [...enabled, ...normal, symbol]
    }
    property bool highlighted: active
    property var iconColor: null
    property var statusColor: null
    property color feedbackColor: spec.active_color ?? Style.accent
    property color completionColor: tones.accent
    readonly property var tones: Style.panelColors(spec)
    readonly property color tint: Style.paint(this, false, false, false).color
    readonly property string fallback: spec.fallback ?? "?"

    signal refresh()
    signal actionRequested(bool byPointer)
    function trigger(byPointer = false) { actionRequested(byPointer) }
    signal adjust(int steps)
    signal feedback(int level, bool muted)
    signal statusFeedback(string label, string value)
    signal activityCompleted(string message)
    property bool alertActive: false
    signal alertRequested(string message)
    signal alertActivated()

    // Accumulate high-resolution touchpad events until a whole step is available.
    property bool fineScroll: false
    property int wheelRemainder: 0
    function scroll(delta, fine = false) {
        const steps = Scroll.steps(this, delta)
        if (steps) {
            fineScroll = fine
            adjust(steps)
            fineScroll = false
        }
    }
}

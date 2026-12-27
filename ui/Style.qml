pragma Singleton
import QtQuick

QtObject {
    readonly property var config: LiveConfig.config
    readonly property string family: config.theme.font
    readonly property color paper: config.theme.paper
    readonly property color ink: config.theme.ink
    readonly property color muted: config.theme.muted
    readonly property color line: config.theme.line
    readonly property color accent: config.theme.accent
    readonly property var palette: config.theme.palette
    readonly property color warm: palette.yellow
    readonly property color cool: seriesColor(palette.blue, [warm])
    readonly property int batteryLowPercent: 20
    readonly property int batteryCriticalPercent: 10

    // Several themes alias their accent to a named hue. Avoid giving two
    // series the same swatch when the palette has another one available.
    function seriesColor(preferred, used) {
        return [preferred, palette.blue, palette.yellow, palette.magenta, palette.green, palette.cyan]
            .find(c => !used.some(other => Qt.colorEqual(c, other))) ?? muted
    }

    // Theme swatches work well on icons but can disappear in small text.
    function luminance(c: color): real {
        function linear(v) {
            return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b)
    }

    function readable(tint: color, tones: var): color {
        const background = luminance(tones.paper) + 0.05
        for (let i = 0; i < 10; ++i) {
            const candidate = Qt.tint(tint, Qt.alpha(tones.ink, i / 10))
            const ratio = (luminance(Qt.tint(tones.paper, candidate)) + 0.05) / background
            if (ratio >= 4.5 || ratio <= 1 / 4.5) return candidate
        }
        return tones.ink
    }

    readonly property real focusWidth: 1.5
    readonly property bool reduced: config.reduced
    readonly property bool motionEnabled: true
    property double lastHintClosed: 0

    readonly property int hoverMs: 150
    readonly property var hoverEase: [0.4, 0, 0.2, 1, 1, 1]
    readonly property int buttonMs: 150
    readonly property var buttonEase: [0, 0, 0.2, 1, 1, 1]
    readonly property int pressMs: 125
    readonly property int feedbackMs: 100
    readonly property var feedbackEase: [0.23, 1, 0.32, 1, 1, 1]
    readonly property int confirmationMs: 140
    readonly property int copiedMs: 1100

    readonly property int popupOpenMs: 285
    readonly property int popupCloseMs: 245
    readonly property int popupDockMs: 215
    readonly property var popupFoldEase: [0.34, 0.1, 0.28, 1, 1, 1]
    readonly property var popupDockEase: [0.22, 0.75, 0.26, 1, 1, 1]
    readonly property var popupReturnEase: [0.38, 0.24, 0.72, 1, 1, 1]
    readonly property var popupSwitchEase: reduced ? layoutEase : [0.28, 0.48, 0.24, 1, 1, 1]
    readonly property real popupTravelScale: 0.95
    readonly property int islandOpenMs: 290
    readonly property int islandCloseMs: 220
    readonly property var islandFoldEase: [0.26, 0.5, 0.26, 1, 1, 1]

    function popupReversalMs(distance) {
        return 100 + 120 * Math.sqrt(distance)
    }

    function islandReversalMs(distance) {
        return 94 + 128 * Math.sqrt(distance)
    }

    // Widen the clock before the panel unfolds below it.
    function islandSpan(reveal) {
        return 1 - Math.pow(1 - reveal, 3)
    }

    // Short moves respond quickly. A full crossing stays under the opening time.
    function popupSwitchMs(from, to) {
        return reduced ? 200 : 158 + Math.round(Math.min(108, Math.abs(to - from) * 0.18))
    }

    function smoothStep(value, start, end) {
        const t = Math.max(0, Math.min(1, (value - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    readonly property real switchFadeStart: 0.37
    readonly property real switchFadeEnd: 0.96
    function popupSwitchOpacity(blend) {
        return smoothStep(blend, switchFadeStart, switchFadeEnd)
    }

    // Invert smoothstep when a switch picks up a partially folded popup.
    function popupSwitchBlend(opacity) {
        if (opacity <= 0 || opacity >= 1) return opacity
        const t = 0.5 + Math.sin(Math.asin(2 * opacity - 1) / 3)
        return switchFadeStart + t * (switchFadeEnd - switchFadeStart)
    }

    // Tie the fade to the visible fold so it reverses with the panel.
    function popupContentOpacity(fold, joined = false) {
        return joined ? smoothStep(fold, 0.44, 0.81) : smoothStep(fold, 0.17, 0.83)
    }

    readonly property int panelIconButtonSize: 32
    readonly property int popupWidth: 322
    readonly property int popupMinWidth: 240
    readonly property int popupInset: 21
    readonly property int popupRadius: 21
    readonly property int rowInset: 9
    readonly property real rowHoverOpacity: 0.12
    readonly property int rowLabelX: rowInset + 27
    readonly property int switchInset: 7
    readonly property int hoverGlowMs: 180
    readonly property int hoverGlowBlur: 7
    readonly property int pillInset: 3
    readonly property int pillLabelGap: 4
    readonly property int pillIconPadding: 7
    readonly property int pillLabelPadding: 9

    readonly property int islandFadeMs: 90

    readonly property int navigationMs: 150
    readonly property int dismissMs: 125
    readonly property int expandMs: 250
    readonly property int collapseMs: 200
    readonly property var layoutEase: [0.77, 0, 0.175, 1, 1, 1]

    readonly property var bar: config.bar ?? ({})
    readonly property int activityBadgeSize: 18
    readonly property int activityShortcutSize: 24
    readonly property int activityInset: activityBadgeSize + 2
    readonly property int clockBadgeMargin: activityInset + 4
    readonly property int diameter: bar.height ?? 36
    readonly property int edge: bar.edge ?? 14
    readonly property int top: bar.top ?? 10

    // A short reading is centred in its reserved width. Move the icon by
    // the same amount without moving the hit target or popup anchor.
    function pillIconOffset(label: Text): real {
        return Math.max(0, (label.width - label.implicitWidth) / 2)
    }

    function panelColors(spec, defaultAccent = accent) {
        const options = spec.popup ?? {}
        return {
            paper: (Array.isArray(options.background) ? options.background[0] : options.background) ?? paper,
            ink: options.color ?? ink,
            accent: options.accent ?? spec.active_color ?? defaultAccent,
            muted: options.muted ?? muted,
            line: options.line ?? line,
            focusWidth: focusWidth,
            motionEnabled: options.duration !== 0,
            family: options.font ?? spec.font ?? family
        }
    }

    function matches(data, conditions) {
        for (const key of Object.keys(conditions)) {
            const test = conditions[key]
            const actual = data[key]
            if (typeof test !== "object") {
                if (test !== actual) return false
                continue
            }
            if (!Number.isFinite(actual)) return false
            if (("lt" in test && actual >= test.lt) || ("lte" in test && actual > test.lte)
                    || ("gt" in test && actual <= test.gt) || ("gte" in test && actual < test.gte))
                return false
        }
        return true
    }

    // Only paint can change with state. Hit targets and popup anchors never
    // depend on this result, even when multiple conditions change at once.
    function paint(widget, hover, open, pressed, iconColor = widget?.iconColor) {
        if (!widget) return {}
        const spec = widget.spec
        const states = spec.states ?? {}
        const highlight = spec.active_color ?? accent
        const result = {
            color: widget.statusColor,
            opacity: spec.opacity ?? 1,
            background: spec.background, radius: spec.radius,
            border_width: spec.border_width, border_color: spec.border_color
        }
        if (widget.active) Object.assign(result, states.active)
        for (const rule of spec.rules ?? []) {
            if (matches(widget.data, rule.when)) Object.assign(result, rule.set)
        }
        if (open) {
            result.background = Qt.alpha(highlight, 0.22)
            Object.assign(result, states.open)
        } else if (hover) {
            result.background = line
            Object.assign(result, states.hover)
        }
        if (pressed) Object.assign(result, states.pressed)
        if (widget.failed) Object.assign(result, states.failed)
        // The default highlight only tints the icon. Explicit state colours
        // also apply to the label, including a low battery percentage.
        result.labelColor = result.color ?? spec.color ?? ink
        const lit = widget.highlighted || open || (hover && spec.popup)
        result.color = result.color ?? (lit ? spec.active_color ?? iconColor ?? accent
                                            : spec.color ?? iconColor ?? ink)
        return result
    }
}

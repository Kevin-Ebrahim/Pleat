pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    required property var light
    readonly property var tones: light.tones
    readonly property var prefs: light.prefs
    readonly property string status: {
        if (light.failed) return "Unavailable"
        if (light.paused) return "Paused until " + Qt.formatTime(new Date(prefs.pauseUntil), "HH:mm")
        const state = light.active ? "On" : "Off"
        return !prefs.daily ? state : state + " until " + light.format(light.active ? prefs.end : prefs.start)
    }
    property bool expanded: false
    property real reveal: 0
    implicitHeight: disclosure.y + disclosure.height + (editor.height + 9) * (Style.reduced ? Number(expanded) : reveal)

    function toggle(pointer) {
        unfold.stop()
        expanded = !expanded
        if (pointer) forceActiveFocus()
        if (pointer && tones.motionEnabled) unfold.start()
        else reveal = Number(expanded)
    }
    NumberAnimation {
        id: unfold
        target: root; property: "reveal"; to: Number(root.expanded)
        duration: Style.reduced ? Style.feedbackMs : root.expanded ? 200 : Style.navigationMs
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.32, 0.72, 0, 1, 1, 1]
    }
    Keys.onEscapePressed: event => {
        if (expanded) {
            toggle(false)
            disclosure.forceActiveFocus()
        } else event.accepted = false
    }

    RadioToggle {
        width: parent.width
        tones: root.tones
        icon: root.light.icon
        fallback: root.light.fallback
        label: width < 246 ? root.status.replace(" until ", " → ") : root.status
        Accessible.name: root.status
        trailingSpace: pause.visible ? 40 : 0
        busy: root.light.busy
        checked: root.light.active
        onToggled: root.light.trigger()
    }
    PanelSelector {
        id: pause
        x: parent.width - 87
        width: 32; height: 32
        visible: root.light.active && !root.light.failed
        enabled: !root.light.busy
        tones: root.tones
        Accessible.name: "Pause Night Light"
        selectedIndex: -1
        model: [{label: "30 minutes", icon: "󰥔", fallback: "30", minutes: 30},
                {label: "1 hour", icon: "󰥔", fallback: "60", minutes: 60}]
        textRole: "label"
        menuWidth: 166
        alignRight: true
        showIndicator: false
        contentItem: Glyph {
            family: root.tones.family
            icon: "󰏤"
            fallback: "Ⅱ"
            size: 16
            tint: pause.hovered ? root.tones.ink : root.tones.muted
            HoverFade on tint { enabled: root.tones.motionEnabled && !pause.visualFocus }
        }
        onActivated: index => root.light.pause(model[index].minutes)
    }
    Rectangle { width: parent.width; y: 46; height: 1; color: root.tones.line }
    SliderControl {
        id: temperature
        y: 65
        width: parent.width
        command: root.light
        tones: root.tones
        enabled: root.light.expected === null && !root.light.intent
    }
    Rectangle {
        id: divider
        width: parent.width; y: temperature.y + temperature.height + 8
        height: 1; color: root.tones.line
    }

    component Label: Text {
        color: root.tones.muted
        font.family: root.tones.family
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    Label {
        id: error
        visible: !!text && !root.light.failed
        y: divider.y + 6; height: 22; width: parent.width
        color: root.tones.accent
        text: root.light.error
    }
    PanelButton {
        id: disclosure
        y: divider.y + 11 + (error.visible ? error.height : 0)
        width: parent.width; height: 34
        tones: root.tones
        label: "Schedule"
        labelOpacity: 0
        Accessible.expandable: true
        Accessible.expanded: root.expanded
        Accessible.description: summary.text
        onActivated: root.toggle(pointerActivation)
        Glyph {
            x: 3; anchors.verticalCenter: parent.verticalCenter
            family: root.tones.family
            icon: "󰥔"; fallback: "◷"
            size: 16; tint: root.tones.muted
        }
        Label {
            id: title
            x: parent.width < 230 ? 24 : 32; height: parent.height
            text: disclosure.label
            color: root.tones.ink
        }
        Label {
            id: summary
            anchors.right: parent.right; anchors.rightMargin: 25
            height: parent.height
            width: parent.width - title.x - title.width - 30
            horizontalAlignment: Text.AlignRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 10
            opacity: 1 - root.reveal
            text: root.prefs.daily ? root.light.format(root.prefs.start)
                + (width < 100 ? "–" : " – ") + root.light.format(root.prefs.end) : "Off"
        }
        Glyph {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            family: root.tones.family
            icon: "󰅀"; fallback: "v"
            tint: root.tones.muted
            rotation: 180 * (Style.reduced ? Number(root.expanded) : root.reveal)
        }
    }

    component TimeField: Item {
        id: field
        required property bool start
        readonly property int minutes: start ? root.prefs.start : root.prefs.end
        readonly property string label: start ? "Start" : "End"
        width: (root.width - 12) / 2; height: 64
        function step(direction) {
            let value = (minutes + direction * 15 + 1440) % 1440
            if (value === (start ? root.prefs.end : root.prefs.start))
                value = (value + direction * 15 + 1440) % 1440
            root.light.schedule(root.prefs.daily, start ? value : root.prefs.start,
                               start ? root.prefs.end : value)
        }
        Label { x: 1; text: field.label; font.pixelSize: 12; height: 24 }
        Rectangle {
            y: 28; width: parent.width; height: 36
            radius: 9; color: Qt.alpha(root.tones.ink, 0.065)
            Label {
                anchors.centerIn: parent
                text: root.light.format(field.minutes)
                color: root.tones.ink
                font.pixelSize: field.width < 125 ? 13 : 15
            }
            Repeater {
                model: 2
                delegate: PanelIconButton {
                    required property int index
                    width: Math.min(34, (field.width - 50) / 2); height: 36
                    x: index === 0 ? 0 : field.width - width
                    tones: root.tones
                    label: field.label + (index ? " later" : " earlier")
                    Accessible.description: root.light.format(field.minutes)
                    icon: index ? "󰐕" : "󰍴"
                    fallback: index ? "+" : "−"
                    size: 14
                    onActivated: field.step(index ? 1 : -1)
                }
            }
        }
    }
    Item {
        id: editor
        y: disclosure.y + disclosure.height + 9
        width: parent.width; height: 110
        opacity: root.reveal
        visible: opacity > 0
        enabled: root.expanded && root.light.expected === null && !root.light.intent
        SegmentedControl {
            width: parent.width
            tones: root.tones
            labels: ["Off", "Daily"]
            selectedIndex: Number(root.prefs.daily)
            onChosen: value => root.light.schedule(!!value, root.prefs.start, root.prefs.end)
        }
        TimeField { y: 46; start: true }
        TimeField { y: 46; start: false; anchors.right: parent.right }
    }
}

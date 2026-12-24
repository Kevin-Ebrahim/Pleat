pragma ComponentBehavior: Bound
import QtQuick
import "../.."

Item {
    id: root
    required property var light
    readonly property var tones: light.tones
    readonly property var prefs: light.prefs
    readonly property bool pausing: light.intent === "pause"
    readonly property var preview: pausing ? false : light.intent === "toggle" ? (light.expected ?? !light.active) : null
    readonly property bool displayedPaused: pausing || (light.paused && preview === null)
    readonly property bool displayedOn: preview ?? light.active
    readonly property string status: {
        if (light.failed) return "Unavailable"
        if (displayedPaused) {
            const until = pausing ? light.plan.pauseEnd(light.pauseMinutes) : prefs.pauseUntil
            return "Paused until " + Qt.formatTime(new Date(until), "HH:mm")
        }
        const state = displayedOn ? "On" : "Off"
        return !prefs.daily ? state : state + " until " + light.format(displayedOn ? prefs.end : prefs.start)
    }
    implicitHeight: disclosure.y + disclosure.height + (editor.height + 9) * disclosure.heightFraction

    function handleEscape() { return disclosure.collapseAndFocus() }

    RadioToggle {
        id: power
        tones: root.tones
        icon: root.light.icon
        iconColor: root.displayedPaused ? Qt.tint(tones.muted, Qt.alpha(tones.accent, 0.45))
                                        : root.displayedOn ? tones.accent : tones.muted
        fallback: root.light.fallback
        label: root.width < 246 ? root.status.replace(" until ", " → ") : root.status
        accessibleName: root.status
        trailingControl: pause
        busy: root.light.busy
        checked: root.light.active
        preview: root.preview
        onToggled: root.light.trigger()
    }
    PanelSelector {
        id: pause
        x: power.switchX - width - 8
        anchors.verticalCenter: power.verticalCenter
        width: 32; height: 32
        visible: root.displayedOn && !root.light.failed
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
            tint: tintFade.value
            ColorFade {
                id: tintFade
                motionEnabled: root.tones.motionEnabled && !pause.visualFocus
                target: pause.hovered ? root.tones.ink : root.tones.muted
            }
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
    DisclosureButton {
        id: disclosure
        y: divider.y + 11 + (error.visible ? error.height : 0)
        tones: root.tones
        label: "Schedule"
        Accessible.description: summary.text
        onTransition: (animated, byPointer) => { if (byPointer) root.forceActiveFocus() }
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
            opacity: 1 - disclosure.reveal
            text: root.prefs.daily ? root.light.format(root.prefs.start)
                + (width < 100 ? "–" : " – ") + root.light.format(root.prefs.end) : "Off"
        }
        Glyph {
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            family: root.tones.family
            icon: "󰅀"; fallback: "v"
            tint: root.tones.muted
            rotation: disclosure.chevronRotation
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
        width: parent.width; height: 154
        opacity: disclosure.reveal
        visible: opacity > 0
        enabled: disclosure.expanded && root.light.expected === null && !root.light.intent
        SegmentedControl {
            width: parent.width
            tones: root.tones
            labels: ["Off", "Daily"]
            selectedIndex: Number(root.prefs.daily)
            onChosen: value => root.light.schedule(!!value, root.prefs.start, root.prefs.end)
        }
        TimeField { y: 46; start: true }
        TimeField { y: 46; start: false; anchors.right: parent.right }
        DayRail {
            id: schedule
            x: 7; y: 124; width: parent.width - 14
            tones: root.tones
            startMinute: root.prefs.start
            endMinute: root.prefs.end
            opacity: root.prefs.daily ? 1 : 0.45
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                x: root.light.plan.minute / 1440 * schedule.width - radius
                width: 10; height: 10; radius: 5
                color: root.tones.ink
                border.width: 2; border.color: root.tones.paper
            }
            Repeater {
                model: ["00", "06", "12", "18", "24"]
                delegate: Label {
                    required property int index
                    required property string modelData
                    x: index * schedule.width / 4 - width / 2
                    y: 10
                    text: modelData
                    font.pixelSize: 11
                }
            }
        }
    }
}
